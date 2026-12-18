import Foundation
import Compression

// Read only named ZIP members in memory. Never expand a path to disk.
private struct WordZip {
    private struct Entry { var offset:Int, size:Int, length:Int, method:Int }
    private var entries = [String:Entry]()
    private let bytes:Data
    private let invalid = Issue("DOCX 数据损坏、已加密或文件过大。")
    init(_ data:Data) throws {
        bytes = data
        func u16(_ i:Int) -> Int { Int(data[i]) + Int(data[i+1])*256 }
        func u32(_ i:Int) -> Int { u16(i) + 65536*u16(i+2) }
        guard data.count >= 22,
              let end = stride(from:data.count-22,through:max(0,data.count-65557),by:-1).first(where:{u32($0)==0x06054b50}),
              u16(end+10)<=4096 else {throw invalid}
        var pos = u32(end+16), total = 0
        for _ in 0..<u16(end+10) {
            guard pos+46<=end, u32(pos)==0x02014b50, u16(pos+8)&1 == 0 else {throw invalid}
            let n = u16(pos+28), local = u32(pos+42), length = u32(pos+24), size = u32(pos+20)
            total += length
            guard pos+46+n<=end, local+30<=data.count, u32(local)==0x04034b50,
                  total<=128*1024*1024, length<=50*1024*1024 else {throw invalid}
            let off = local+30+u16(local+26)+u16(local+28)
            guard off+size<=data.count else { throw invalid }
            let name = String(decoding:data[pos+46..<pos+46+n],as:UTF8.self)
            if name.hasPrefix("word/"), !name.contains(".."), !name.contains("\\") {
                entries[name] = Entry(offset:off,size:size,length:length,method:u16(pos+10))
            }
            pos += 46+n+u16(pos+30)+u16(pos+32)
        }
    }
    func read(_ name:String) throws -> Data? {
        guard let entry = entries[name] else {return nil}
        guard entry.length>0, entry.size>0 else {throw invalid}
        let data = bytes.subdata(in:entry.offset..<entry.offset+entry.size)
        if entry.method==0, entry.length==entry.size {return data}
        guard entry.method==8 else {throw invalid}
        var buf = Data(count:entry.length+1)
        let count = buf.withUnsafeMutableBytes { out in
            data.withUnsafeBytes { src in
                compression_decode_buffer(out.baseAddress!.assumingMemoryBound(to:UInt8.self),entry.length+1,
                    src.baseAddress!.assumingMemoryBound(to:UInt8.self),entry.size,nil,COMPRESSION_ZLIB)
            }
        }
        guard count == entry.length else {throw invalid}
        buf.removeLast()
        return buf
    }
}

struct WordBody {
    var blocks:[Segment]
    var images:[Data]
    init(data:Data) throws {
        let zip = try WordZip(data)
        guard let xml = try zip.read("word/document.xml"), xml.count < 16_000_000 else { throw Issue("未找到 Word 正文。") }
        let delegate = WordParser()
        for item in [try zip.read("word/_rels/document.xml.rels"),xml].compactMap({$0}) {
            guard !item.contains(Data("<!DOCTYPE".utf8)), !item.contains(Data("<!ENTITY".utf8)) else {throw Issue("不支持含外部实体的文档。")}
            let parser = XMLParser(data:item)
            parser.shouldResolveExternalEntities = false
            parser.externalEntityResolvingPolicy = .never
            parser.delegate = delegate
            guard parser.parse() else {throw Issue("Word 文档结构无效。")}
        }
        blocks = delegate.blocks
        images = try delegate.media.prefix(99).compactMap {try zip.read("word/"+$0)}
        guard !blocks.isEmpty || !images.isEmpty else {throw Issue("未找到可提取的 Word 内容。")}
    }
}

private final class WordParser:NSObject,XMLParserDelegate {
    var blocks = [Segment](), media = [String](), paths = [String:String]()
    var text = "", cell = "", row = [String](), table = [[String]]()
    var inText = false, depth = 0
    func parser(_ parser:XMLParser,didStartElement n:String,namespaceURI:String?,qualifiedName:String?,attributes a:[String:String]) {
        switch n {
        case "Relationship":
            if let key = a["Id"], let target = a["Target"], a["TargetMode"] != "External",
                target.hasPrefix("media/"), !target.contains("..") {paths[key]=target}
        case "a:blip","v:imagedata":
            if let name = paths[a["r:embed"] ?? a["r:id"] ?? ""], !media.contains(name) {media.append(name)}
        case "w:tbl": depth += 1
        case "w:t": inText = true
        case "w:tab": text += "\t"
        case "w:br": text += "\n"
        default: break
        }
    }
    func parser(_ parser:XMLParser,foundCharacters s:String) { if inText {text+=s} }
    func parser(_ parser:XMLParser,didEndElement n:String,namespaceURI:String?,qualifiedName:String?) {
        switch n {
        case "w:t": inText=false
        case "w:p":
            if !text.isEmpty {
                if depth>0 { cell += (cell.isEmpty ? "" : " ") + text }
                else {blocks.append(Segment(text))}
            }
            text=""
        case "w:tc" where depth==1: row.append(cell);cell=""
        case "w:tr" where depth==1: if !row.isEmpty {table.append(row)};row=[]
        case "w:tbl":
            depth -= 1
            if depth==0 && !table.isEmpty {
                blocks.append(Segment(Tables.plain(table),kind:"table",grid:table));table=[]
            }
        default:break
        }
    }
}
