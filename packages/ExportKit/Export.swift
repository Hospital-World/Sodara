import Foundation

enum Format: String, CaseIterable {
    case docx, pdf, xlsx, md, txt, json, jsonl, tsv, csv, html
    var label: String { self == .md ? "Markdown" : rawValue.uppercased() }
}
extension ResultFile {
    var tables: [[[String]]] { pages.flatMap(\.blocks).compactMap(\.grid) }
    var markdown: String {
        pages.map { page in
            if page.error != nil {return page.text}
            return page.blocks.map { block -> String in
                if let grid = block.grid, let header = grid.first {
                    var lines = grid.map { row in "| " + row.map { $0.replacingOccurrences(of:"|",with:"\\|").replacingOccurrences(of:"\n",with:"<br>") }.joined(separator:" | ") + " |" }
                    lines.insert("|" + String(repeating:" --- |",count:header.count),at:1)
                    return lines.joined(separator:"\n")
                }
                switch block.kind {
                case "title": return "# " + block.text
                case "paragraph_title": return "## " + block.text
                case "formula":
                    if block.text.hasPrefix("\\[") || block.text.hasPrefix("$") {return block.text}
                    return "$$\n" + block.text + "\n$$"
                default: return block.text
                }
            }.joined(separator:"\n\n")
        }.joined(separator:"\n\n---\n\n")
    }
    func payload(_ format:Format) throws -> [Data] {
        switch format {
        case .docx: return [try word()]
        case .xlsx: return [try excel()]
        case .pdf: return [try readingPDF()]
        case .html: return [Data(html.utf8)]
        case .txt: return [Data(text.utf8)]
        case .md: return [Data(markdown.utf8)]
        case .jsonl:
            let enc=JSONEncoder()
            enc.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
            var stream=Data()
            for page in pages {
                stream.append(try enc.encode(ResultFile(name:name,pages:[page])))
                stream.append(10)
            }
            return [stream]
        case .tsv:
            func field(_ value:String)->String {
                let clean=value.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\r",with:"\\r")
                    .replacingOccurrences(of:"\t",with:"\\t").replacingOccurrences(of:"\n",with:"\\n")
                let first=clean.trimmingCharacters(in:.whitespacesAndNewlines).first
                return (first.map{"=+-@＝＋－＠".contains($0)} == true ? "'":"")+clean
            }
            var lines=["page\torder\tid\tkind\ttext\tconfidence\tpolygon\tmethod"]
            for page in pages {
                if page.error != nil {lines.append("\(page.number)\t0\t\terror\t"+field(page.text)+"\t\t\t");continue}
                for (index,b) in page.blocks.enumerated() {
                    let poly=String(decoding:try JSONEncoder().encode(b.polygon),as:UTF8.self)
                    let row=[String(page.number),String(index+1),b.id.uuidString,b.kind,b.text,b.confidence.map{String($0)} ?? "",poly,b.model ?? page.method]
                    lines.append(row.map(field).joined(separator:"\t"))
                }
            }
            return [Data(("\u{feff}"+lines.joined(separator:"\r\n")).utf8)]
        case .json:
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
            return [try enc.encode(self)]
        case .csv:
            guard !tables.isEmpty else {throw Issue("未检测到结构化表格。请框选表格后使用增强提取。")}
            return tables.map { table in
                let content = table.map { row in row.map { value -> String in
                    let first = value.trimmingCharacters(in:.whitespacesAndNewlines).first
                    let dangerous = first.map { "=+-@＝＋－＠".contains($0) } == true || value.first.map { "\t\r\n".contains($0) } == true
                    return "\"" + (dangerous ? "'" : "") + value.replacingOccurrences(of:"\"",with:"\"\"") + "\""
                }.joined(separator:",") }.joined(separator:"\r\n")
                return Data(("\u{feff}"+content).utf8)
            }
        }
    }
    var safeName: String {
        let base = ((name as NSString).lastPathComponent as NSString).deletingPathExtension
        let s = String(base.prefix(75)).replacingOccurrences(of:":",with:"-").trimmingCharacters(in:CharacterSet(charactersIn:". "))
        return s.isEmpty ? "Sodara" : s
    }
    func write(_ format:Format, into directory:URL, originalStem:String?=nil) throws {
        let files = try payload(format)
        for (i,bytes) in files.enumerated() {
            let base = (originalStem ?? safeName) + (files.count>1 ? "-表格\(i+1)" : "")
            var n = 1
            while true {
                let target = directory.appendingPathComponent(base+(n==1 ? "" : " (\(n))")).appendingPathExtension(format.rawValue)
                do { try bytes.write(to:target,options:.withoutOverwriting); break }
                catch CocoaError.fileWriteFileExists { n += 1 }
            }
        }
    }
}
