import Foundation
import CryptoKit

enum Pack: String, CaseIterable, Identifiable {
    case small,tiny,medium,enhanced
    var id: String { rawValue }
    var label: String { self == .enhanced ? "PaddleOCR-VL-1.8" : "PP-OCRv6 " + rawValue.capitalized }
    var detail:String {
        switch self {
        case .small:return "日常文档和截图"
        case .tiny:return "轻量快速，适合简单印刷件"
        case .medium:return "精细识别，适合复杂字形和扫描件"
        case .enhanced:return "表格、公式和多栏文档，含 PP-DocLayoutV4"
        }
    }
    var files:[Artifact] { Catalog.list[rawValue] ?? [] }
    var bytes:Int64 { files.reduce(0){ $0+$1.size } }
    var version:String { String(files.first?.revision.prefix(8) ?? "") }
    var location:URL {
        if self == .small { return Catalog.resources.appendingPathComponent("small") }
        return Catalog.support.appendingPathComponent(rawValue)
    }
    var stage:URL { Catalog.cache.appendingPathComponent(rawValue+"-"+version) }
    var available:Bool {
        !files.isEmpty && files.allSatisfy { $0.matchesSize(location.appendingPathComponent($0.name)) }
    }
    func verify(at directory:URL,load:Bool = true,cpu:Bool=false) throws {
        guard !files.isEmpty else {throw Issue("模型清单不可用。")}
        for part in files {
            try Task.checkCancellation()
            guard try part.valid(directory.appendingPathComponent(part.name)) else {throw Issue("文件校验失败 · \(part.name)")}
        }
        if load {
            let worker=try Worker(rawValue,directory,cpu:cpu)
            worker.stop()
        }
    }
}

enum Catalog {
    static let resources = Bundle.main.resourceURL!
    static let support=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Sodara/Models")
    static let cache=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("Sodara/Downloads")
    static let list:[String:[Artifact]] = {
        do {return try JSONDecoder().decode([String:[Artifact]].self,from:Data(contentsOf:resources.appendingPathComponent("models.json")))}
        catch {return [:]}
    }()
    static func size(_ bytes:Int64)->String {ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)}
    static func ensure(_ folder:URL) throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    }
    static var free:Int64 {
        let url=FileManager.default.homeDirectoryForCurrentUser
        return (try? url.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity).map(Int64.init) ?? 0
    }
}
enum Mirror:String, CaseIterable, Identifiable {
    case auto="自动选择",scope="ModelScope",hub="Hugging Face",mirror="HF-Mirror"
    var id:String {rawValue}
    func url(_ item:Artifact) -> URL {
        let host=self == .scope ? "modelscope.cn/models" : self == .mirror ? "hf-mirror.com" : "huggingface.co"
        let revision=self == .scope ? item.msRevision : item.revision
        return URL(string:"https://\(host)/PaddlePaddle/\(item.repo)/resolve/\(revision)/\(item.path)")!
    }
}

struct Artifact:Codable {
    let name:String, repo:String, revision:String, msRevision:String, path:String, sha256:String
    let gitBlob:String?
    let size:Int64
    func matchesSize(_ url:URL)->Bool {
        guard let a=try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey]) else {return false}
        return a.isRegularFile==true && a.isSymbolicLink != true && a.fileSize == Int(size)
    }
    func valid(_ url:URL) throws -> Bool {
        guard matchesSize(url) else {return false}
        let file=try FileHandle(forReadingFrom:url)
        defer {try? file.close()}
        var hash=SHA256()
        while let bytes=try file.read(upToCount:1<<20),!bytes.isEmpty {
            try Task.checkCancellation()
            hash.update(data:bytes)
        }
        return hash.finalize().map {String(format:"%02x",$0)}.joined()==sha256
    }
}
