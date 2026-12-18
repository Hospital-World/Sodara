import Foundation

extension Pack {
    var specification:String {
        let size=String(format:bytes>=1_000_000_000 ? "%.2f GB":"%.1f MB",Double(bytes)/(bytes>=1_000_000_000 ? 1e9:1e6))
        return (self == .enhanced ? "GGUF · BF16 + ONNX · FP32":"ONNX · FP32")+"  ·  "+size
    }
    var collection:URL {
        URL(string:"https://huggingface.co/collections/PaddlePaddle/"+(self == .enhanced ? "paddleocr-vl-18":"pp-ocrv6"))!
    }
    var repositories:[String] {Set(files.map(\.repo)).sorted()}
    func role(_ repo:String)->String {
        if repo.contains("Layout") {return "版面分析"}
        if repo.contains("GGUF") {return "视觉语言识别"}
        return repo.contains("_det_") ? "文字检测":"文字识别"
    }
    func official(_ repo:String)->URL {URL(string:"https://huggingface.co/PaddlePaddle/"+repo)!}
}

struct ModelUpdate {
    let changed:[String]
    let sources:String
    let checked=Date()
    var summary:String {changed.isEmpty ? "与发布清单一致":"发现文件更新"}
    var detail:String {
        changed.isEmpty ? "模型和配置文件与 Sodara 清单一致。" :
        "有变化的文件："+changed.joined(separator:"、")+"。当前版本仍使用已验证的模型，请等待 Sodara 更新清单。"
    }
}

// Compare only the files used by the engine. Repository commits also change for documentation.
enum ModelUpdates {
    private struct Hub:Decodable {
        struct File:Decodable {
            struct LFS:Decodable {let sha256:String}
            let rfilename:String
            let lfs:LFS?
            let blobId:String?
        }
        let siblings:[File]
    }
    private struct Scope:Decodable {
        struct Payload:Decodable {
            struct File:Decodable {let Path:String;let Sha256:String?}
            let Files:[File]
        }
        let Data:Payload
    }
    static func compare(_ data:Data,files:[Artifact],source:Mirror) throws -> [String] {
        let decoder=JSONDecoder()
        var hashes=[String:String]()
        if source == .scope {
            for file in try decoder.decode(Scope.self,from:data).Data.Files {hashes[file.Path]=file.Sha256}
        } else {
            for file in try decoder.decode(Hub.self,from:data).siblings {
                hashes[file.rfilename]=file.lfs?.sha256 ?? file.blobId
            }
        }
        var changes=[String]()
        for file in files {
            guard let hash=hashes[file.path],(hash.count==64 || (hash.count==40 && source != .scope)),
                  hash.allSatisfy({$0.isHexDigit}) else {throw Issue("无法核对 "+file.path)}
            let expected=hash.count==64 ? file.sha256:file.gitBlob
            guard let expected else {throw Issue("缺少校验信息")}
            if hash.lowercased() != expected {changes.append(file.repo+"/"+file.path)}
        }
        return changes
    }
    static func check(_ pack:Pack,preferred:Mirror,fallback:Bool) async throws -> ModelUpdate {
        guard !pack.files.isEmpty else {throw Issue("模型清单不可用")}
        var order:[Mirror]=preferred == .auto ? []:[preferred]
        if preferred == .auto || fallback {
            for item in [Mirror.hub,.scope,.mirror] where !order.contains(item) {order.append(item)}
        }
        let config=URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource=12
        config.urlCache=nil
        config.httpShouldSetCookies=false
        let session=URLSession(configuration:config)
        defer {session.invalidateAndCancel()}
        var changes=[String](),used=[String]()
        for repo in pack.repositories {
            var matched=false
            for source in order {
                try Task.checkCancellation()
                let host=source == .hub ? "huggingface.co":"hf-mirror.com"
                let address=source == .scope
                    ? "https://modelscope.cn/api/v1/models/PaddlePaddle/\(repo)/repo/files?Revision=master&Recursive=true"
                    : "https://\(host)/api/models/PaddlePaddle/\(repo)?blobs=true"
                do {
                    let (data,response)=try await session.data(from:URL(string:address)!)
                    guard (response as? HTTPURLResponse)?.statusCode==200,response.url?.scheme=="https" else {continue}
                    changes+=try compare(data,files:pack.files.filter{$0.repo==repo},source:source)
                    if !used.contains(source.rawValue) {used.append(source.rawValue)}
                    matched=true
                    break
                } catch {continue}
            }
            guard matched else {throw Issue("未能核对"+pack.role(repo)+"，请切换下载源重试。")}
        }
        return ModelUpdate(changed:changes,sources:used.joined(separator:"、"))
    }
}
