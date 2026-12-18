import Foundation
import AppKit

struct Issue: LocalizedError {
    var errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

struct Segment: Codable, Identifiable {
    var id = UUID()
    var kind: String
    var original: String
    var text: String
    var polygon: [Double]
    var confidence: Double?
    var grid: [[String]]?
    var latex: String?
    var model: String?
    var bounds: CGRect? {
        guard polygon.count == 8 else { return nil }
        let x = [0,2,4,6].map { polygon[$0] }, y = [1,3,5,7].map { polygon[$0] }
        return CGRect(x:x.min()!, y:y.min()!, width:x.max()!-x.min()!, height:y.max()!-y.min()!)
    }
    init(_ text:String, kind:String = "text", polygon:[Double] = [], confidence:Double? = nil, grid:[[String]]? = nil) {
        self.kind = kind
        self.polygon = polygon
        self.confidence = confidence
        original = text
        self.grid = grid ?? (kind == "table" ? Tables.parse(text) : nil)
        self.text = self.grid.map(Tables.plain) ?? text
        if kind == "formula" { latex = text }
    }
    // Coordinates are normalized in a top-left origin reference frame.
    func rotated(by degrees:Int) -> Segment {
        let angle=(degrees % 360 + 360) % 360
        guard angle != 0,polygon.count==8 else {return self}
        var result=self
        for i in stride(from:0,to:8,by:2) {
            let x=polygon[i],y=polygon[i+1]
            let point:(Double,Double)
            switch angle {
            case 90:point=(1-y,x)
            case 180:point=(1-x,1-y)
            default:point=(y,1-x)
            }
            result.polygon[i]=point.0
            result.polygon[i+1]=point.1
        }
        return result
    }
    mutating func edit(_ value:String) {
        text = value
        if kind == "formula" { latex = value }
        if kind == "table" { grid = Tables.parse(value) }
    }
}

struct Sheet: Codable, Identifiable {
    var id: Int { number }
    var number: Int
    var width = 0, height = 0, rotation = 0
    var method = ""
    var displayMethod:String {
        if method.hasSuffix(" · 增强失败回退") {return "Small（增强回退）"}
        return method.components(separatedBy:" · ").first ?? method
    }
    var blocks: [Segment] = []
    var error: String?
    var text: String {
        if let error { return "〔第 \(number) 页未提取 · \(error)〕" }
        return blocks.map(\.text).joined(separator:"\n")
    }
}
struct ResultFile: Codable {
    var schemaVersion = 1
    var name: String
    var pages: [Sheet] = []
    var text: String { pages.map(\.text).joined(separator:"\n\n") }
    static func load(_ data:Data) throws -> Self {
        let doc = try JSONDecoder().decode(Self.self,from:data)
        guard doc.schemaVersion == 1, (1...100).contains(doc.pages.count),
              Set(doc.pages.map(\.number)).count == doc.pages.count,
              doc.pages.allSatisfy({ page in
                  (1...100).contains(page.number) && [0,90,180,270].contains(page.rotation) &&
                  Set(page.blocks.map(\.id)).count == page.blocks.count &&
                  page.blocks.allSatisfy { (0...1).contains($0.confidence ?? 1) && ($0.polygon.isEmpty || $0.polygon.count == 8) && $0.polygon.allSatisfy { (0...1).contains($0) } }
              }) else { throw Issue("文件不是有效的 Sodara 校对文档。") }
        return doc
    }
}

enum Tables {
    static func plain(_ grid:[[String]]) -> String {
        grid.map { $0.joined(separator:"\t") }.joined(separator:"\n")
    }
    static func parse(_ raw:String) -> [[String]]? {
        let text = raw.replacingOccurrences(of:"\r",with:"")
        var rows = [[String]]()
        if text.contains("<fcel>") || text.contains("<ecel>") {
            for row in text.components(separatedBy:"<nl>") {
                let cells = ["<fcel>","<ecel>","<lcel>","<ucel>","<xcel>"].reduce(row){ $0.replacingOccurrences(of:$1,with:"\t") }.components(separatedBy:"\t")
                if cells.count > 1 { rows.append(cells.dropFirst().map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }) }
            }
        } else if text.contains("<tr") {
            let pattern = #"(?is)<t[dh]\b[^>]*>(.*?)</t[dh]>"#
            guard let cell = try? NSRegularExpression(pattern:pattern) else { return nil }
            for row in text.components(separatedBy:"</tr>") {
                let cells = cell.matches(in:row,range:NSRange(row.startIndex...,in:row)).map {
                    (row as NSString).substring(with:$0.range(at:1)).replacingOccurrences(of:"<[^>]*>",with:"",options:.regularExpression)
                }
                if !cells.isEmpty {rows.append(cells)}
            }
        } else {
            for line in text.split(separator:"\n",omittingEmptySubsequences:false) {
                if line.contains("\t") { rows.append(line.components(separatedBy:"\t")) }
                else if line.hasPrefix("|") && line.hasSuffix("|") {
                    let cells = line.dropFirst().dropLast().components(separatedBy:"|").map { $0.trimmingCharacters(in:.whitespaces) }
                    if !cells.allSatisfy({ $0.trimmingCharacters(in:CharacterSet(charactersIn:"-: ")).isEmpty }) {rows.append(cells)}
                } else if !line.isEmpty {return nil}
            }
        }
        guard !rows.isEmpty, let w = rows.map(\.count).max(), w > 0, w<=512, rows.count*w < 500000 else {return nil}
        return rows.map { $0 + [String](repeating:"",count:w-$0.count) }
    }
}
