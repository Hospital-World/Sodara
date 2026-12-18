import Foundation

struct Transfer {
    let preferred:Mirror
    let fallback:Bool
    let session: URLSession
    private let address: @Sendable (Mirror,Artifact) -> URL
    init(_ preferred:Mirror,_ fallback:Bool, address:@escaping @Sendable (Mirror,Artifact)->URL = { $0.url($1) }) {
        self.address=address
        self.preferred=preferred;self.fallback=fallback
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil
        config.httpShouldSetCookies=false
        config.timeoutIntervalForRequest=25
        config.timeoutIntervalForResource=300
        session=URLSession(configuration:config)
    }
    func request(_ mirror:Mirror,_ item:Artifact,_ start:Int64,_ end:Int64)->URLRequest {
        var req=URLRequest(url:address(mirror,item))
        req.setValue("bytes=\(start)-\(end)",forHTTPHeaderField:"Range")
        req.setValue("identity",forHTTPHeaderField:"Accept-Encoding")
        return req
    }
    func probes(_ item:Artifact) async -> [(Mirror,Int)] {
        await withTaskGroup(of:(Mirror,Int).self){ group in
            for host in Mirror.allCases where host != .auto {
                group.addTask {
                    let start=Date()
                    do {
                        var req=request(host,item,0,63);req.timeoutInterval=5
                        let (stream,response)=try await session.bytes(for:req)
                        guard let http=response as? HTTPURLResponse, http.url?.scheme=="https",
                              [200,206].contains(http.statusCode) else {return(host,-1)}
                        var count=0
                        for try await _ in stream {count+=1;if count==64 {break}}
                        return(host,count==64 ? Int(Date().timeIntervalSince(start)*1000) : -1)
                    } catch {return(host,-1)}
                }
            }
            var pairs=[(Mirror,Int)]()
            for await pair in group { pairs.append(pair) }
            return pairs.sorted { a,b in
                let aTime=a.1<0 ? Int.max : a.1+(a.0 == .mirror ? 100:0)
                let bTime=b.1<0 ? Int.max : b.1+(b.0 == .mirror ? 100:0)
                return aTime<bTime
            }
        }
    }

    typealias Progress = @Sendable (Double,String) async -> Void
    func fetch(_ pack:Pack,at folder:URL,availableSpace:Int64=Catalog.free,progress:Progress) async throws {
        try Catalog.ensure(folder)
        guard let sample=pack.files.first else {throw Issue("未找到模型清单。")}
        guard availableSpace > pack.bytes+50_000_000 else {throw Issue("磁盘可用空间不足，请先释放空间。")}
        var sources=[Mirror]()
        if preferred != .auto {sources.append(preferred)}
        if preferred == .auto || fallback {
            await progress(0,"正在测试下载源…")
            sources += await probes(sample).map(\.0).filter { $0 != preferred }
        }
        try Task.checkCancellation()
        var completed:Int64=0
        for item in pack.files {
            let target=folder.appendingPathComponent(item.name)
            if try item.valid(target) {completed+=item.size;continue}
            let part=target.appendingPathExtension("part")
            var failure="所有下载源均不可用"
            for host in sources {
                try Task.checkCancellation()
                do {
                    if !FileManager.default.fileExists(atPath:part.path) {try Data().write(to:part)}
                    let file=try FileHandle(forWritingTo:part)
                    defer {try? file.close()}
                    var start=Int64(try file.seekToEnd())
                    if start>=item.size {try file.truncate(atOffset:0);start=0}
                    var restarted=false
                    while start<item.size {
                        try Task.checkCancellation()
                        let end=min(item.size-1,start+8*1024*1024-1)
                        await progress(Double(completed+start)/Double(pack.bytes),host.rawValue+" · "+item.name)
                        let (temp,response)=try await session.download(for:request(host,item,start,end))
                        defer {try? FileManager.default.removeItem(at:temp)}
                        guard let http=response as? HTTPURLResponse,http.url?.scheme=="https" else {throw Issue("非安全响应")}
                        let length=Int64(try temp.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)
                        if http.statusCode==200 && length==item.size {
                            try file.truncate(atOffset:0);start=0
                        } else {
                            guard http.statusCode==206, length==end-start+1,
                                  http.value(forHTTPHeaderField:"Content-Range")=="bytes \(start)-\(end)/\(item.size)" else {
                                if start>0 && !restarted && [206,416].contains(http.statusCode) {
                                    try file.truncate(atOffset:0)
                                    start=0
                                    restarted=true
                                    continue
                                }
                                throw Issue("下载响应异常 · HTTP \(http.statusCode)")
                            }
                        }
                        let input=try FileHandle(forReadingFrom:temp)
                        defer {try? input.close()}
                        while let chunk=try input.read(upToCount:1<<20), !chunk.isEmpty {
                            try Task.checkCancellation()
                            try file.write(contentsOf:chunk);start+=Int64(chunk.count)
                        }
                    }
                    try file.synchronize()
                    guard try item.valid(part) else {
                        try file.truncate(atOffset:0);throw Issue("SHA-256 校验不符")
                    }
                    if FileManager.default.fileExists(atPath:target.path) {try FileManager.default.removeItem(at:target)}
                    try FileManager.default.moveItem(at:part,to:target)
                    completed+=item.size
                    break
                } catch {
                    try Task.checkCancellation()
                    failure=host.rawValue+" · "+error.localizedDescription
                }
            }
            guard try item.valid(target) else {throw Issue(failure+"。可继续下载、手动切换源或导入离线包。")}
        }
    }

    static func copy(_ pack:Pack,from source:URL,to dest:URL) throws {
        let fm=FileManager.default
        let info=try source.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard info.isDirectory==true,info.isSymbolicLink != true else {throw Issue("请选择模型包文件夹。")}
        guard Catalog.free>pack.bytes+50_000_000 else {throw Issue("磁盘空间不足。")}
        for part in pack.files {
            let src=source.appendingPathComponent(part.name)
            guard try part.valid(src) else {throw Issue("离线包文件缺失或损坏 · "+part.name)}
        }
        try fm.createDirectory(at:dest,withIntermediateDirectories:false)
        do {
            for part in pack.files {
                try Task.checkCancellation()
                let from=source.appendingPathComponent(part.name),to=dest.appendingPathComponent(part.name)
                try fm.copyItem(at:from,to:to)
                guard try part.valid(to) else {throw Issue("复制后校验失败。")}
            }
        } catch {try? fm.removeItem(at:dest);throw error}
    }

    static func activate(_ pack:Pack,from stage:URL,cpu:Bool,into directory:URL=Catalog.support) throws {
        guard pack != .small else {throw Issue("内置模型不可替换。")}
        try pack.verify(at:stage,cpu:cpu)
        try Task.checkCancellation()
        try Catalog.ensure(directory)
        let destination=directory.appendingPathComponent(pack.rawValue)
        let fm=FileManager.default
        if fm.fileExists(atPath:destination.path) {
            _ = try fm.replaceItemAt(destination,withItemAt:stage,options:.usingNewMetadataOnly)
        } else {try fm.moveItem(at:stage,to:destination)}
    }
}
