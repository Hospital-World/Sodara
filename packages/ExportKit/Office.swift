import Foundation
import zlib

// Small, uncompressed OPC packages. Only application-defined ASCII entry names
// are allowed. No shell, temporary files or external Office installation.
private struct Archive {
    var body = Data(), directory = Data()
    var count = 0
    mutating func add(_ path: String, _ xml: String) throws {
        let name = Data(path.utf8)
        let data = Data(("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" + xml).utf8)
        guard count < 65534, body.count + data.count + directory.count < 512_000_000 else {
            throw Issue("文档过大，请分批导出。")
        }
        let sum = data.withUnsafeBytes { crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(data.count)) }
        var common = Data()
        for value in [20,0,0,0,33] {common.u16(value)}
        common.u32(Int(sum)); common.u32(data.count); common.u32(data.count)
        common.u16(name.count); common.u16(0)
        directory.u32(0x02014b50); directory.u16(20); directory.append(common)
        directory.u16(0); directory.u16(0); directory.u16(0); directory.u32(0)
        directory.u32(body.count); directory.append(name)
        body.u32(0x04034b50); body.append(common); body.append(name); body.append(data)
        count += 1
    }
    mutating func finish() -> Data {
        let offset = body.count
        body.append(directory)
        body.u32(0x06054b50); body.u32(0); body.u16(count); body.u16(count)
        body.u32(directory.count); body.u32(offset); body.u16(0)
        return body
    }
}
private extension Data {
    mutating func u16(_ n:Int) {var v=UInt16(n).littleEndian; Swift.withUnsafeBytes(of:&v){append(contentsOf:$0)}}
    mutating func u32(_ n:Int) {var v=UInt32(n).littleEndian; Swift.withUnsafeBytes(of:&v){append(contentsOf:$0)}}
}

extension String {
    var xmlText: String {
        let scalars = unicodeScalars.filter { s in
            [9,10,13].contains(s.value) || (s.value >= 32 && s.value != 0xfffe && s.value != 0xffff)
        }
        return String(scalars).replacingOccurrences(of:"&",with:"&amp;")
            .replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
    }
}

private let relationships = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
private let relRoot = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
private let contentRoot = """
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>
"""
private func package(_ main:String, _ type:String, _ parts:String="") throws -> Archive {
    var doc=Archive()
    try doc.add("_rels/.rels",relRoot+"<Relationship Id=\"rId1\" Type=\"\(relationships)/officeDocument\" Target=\"\(main)\"/></Relationships>")
    try doc.add("[Content_Types].xml",contentRoot+"<Override PartName=\"/\(main)\" ContentType=\"application/vnd.openxmlformats-officedocument.\(type).main+xml\"/>\(parts)</Types>")
    return doc
}

extension ResultFile {
    func word() throws -> Data {
        var archive=try package("word/document.xml","wordprocessingml.document")
        func paragraph(_ text:String, title:Bool=false)->String {
            let runs = text.xmlText.replacingOccurrences(of:"\t",with:"</w:t><w:tab/><w:t xml:space=\"preserve\">")
                .replacingOccurrences(of:"\n",with:"</w:t><w:br/><w:t xml:space=\"preserve\">")
            let font = title ? "<w:b/><w:sz w:val=\"32\"/>":"<w:sz w:val=\"22\"/>"
            return "<w:p><w:r><w:rPr>\(font)</w:rPr><w:t xml:space=\"preserve\">\(runs)</w:t></w:r></w:p>"
        }
        var xml = "<w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:body>"
        for (index,page) in pages.enumerated() {
            if index>0 {xml += "<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>"}
            if page.error != nil {xml += paragraph(page.text); continue}
            for block in page.blocks {
                if let grid=block.grid, let width=grid.map(\.count).max(),width>0 {
                    let borders = ["top","left","bottom","right","insideH","insideV"].map {
                        "<w:\($0) w:val=\"single\" w:sz=\"4\" w:color=\"B9CED9\"/>"
                    }.joined()
                    xml += "<w:tbl><w:tblPr><w:tblW w:w=\"5000\" w:type=\"pct\"/><w:tblBorders>\(borders)</w:tblBorders></w:tblPr><w:tblGrid>"
                    xml += String(repeating:"<w:gridCol w:w=\"\(9000/width)\"/>",count:width)+"</w:tblGrid>"
                    for row in grid {
                        xml += "<w:tr>"+row.map{"<w:tc>"+paragraph($0)+"</w:tc>"}.joined()+"</w:tr>"
                    }
                    xml += "</w:tbl><w:p/>"
                } else {xml += paragraph(block.text,title:block.kind.contains("title"))}
            }
        }
        try archive.add("word/document.xml",xml+"<w:sectPr><w:pgSz w:w=\"11906\" w:h=\"16838\"/></w:sectPr></w:body></w:document>")
        return archive.finish()
    }

    func excel() throws -> Data {
        let ns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        var listing = [["页码","序号","类型","校对文本","置信度"]]
        for page in pages {
            if page.error != nil {listing.append([String(page.number),"","错误",page.text,""]);continue}
            for (i,block) in page.blocks.enumerated() {
                listing.append([String(page.number),String(i+1),block.kind,block.text,block.confidence.map { String(format:"%.1f%%",$0*100) } ?? ""])
            }
        }
        let sheets = [listing] + tables
        guard sheets.count < 65530 else {throw Issue("工作表过多，请分批导出。")}
        let parts=sheets.indices.map{"<Override PartName=\"/xl/worksheets/sheet\($0+1).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"}.joined()
        var archive=try package("xl/workbook.xml","spreadsheetml.sheet",parts)
        var book="<workbook xmlns=\"\(ns)\" xmlns:r=\"\(relationships)\"><sheets>", rels=relRoot
        for (i,rows) in sheets.enumerated() {
            let id=i+1,name=i==0 ? "全文":"表格 \(i)"
            book += "<sheet name=\"\(name)\" sheetId=\"\(id)\" r:id=\"rId\(id)\"/>"
            rels += "<Relationship Id=\"rId\(id)\" Type=\"\(relationships)/worksheet\" Target=\"worksheets/sheet\(id).xml\"/>"
            let cols = i==0 ? "<col min=\"1\" max=\"3\" width=\"12\" customWidth=\"1\"/><col min=\"4\" max=\"4\" width=\"76\" customWidth=\"1\"/><col min=\"5\" max=\"5\" width=\"14\" customWidth=\"1\"/>" : "<col min=\"1\" max=\"\(max(1,rows.map(\.count).max() ?? 1))\" width=\"24\" customWidth=\"1\"/>"
            var xml="<worksheet xmlns=\"\(ns)\"><cols>\(cols)</cols><sheetData>"
            for (j,row) in rows.enumerated() {
                guard j < 1048576,row.count<=16384 else {throw Issue("行列数超出 Excel 限制，请分批导出。")}
                xml += "<row r=\"\(j+1)\">"
                for value in row {
                    guard value.utf16.count <= 32767 else {throw Issue("单元格超过 Excel 字数上限，请改用 Word 或 JSON。")}
                    // Preserve leading zeros and formula-like OCR as literal strings.
                    let text=value.xmlText.replacingOccurrences(of:"_([xX][0-9A-Fa-f]{4}_)",with:"_x005F_$1",options:.regularExpression)
                    xml += "<c t=\"inlineStr\"><is><t xml:space=\"preserve\">\(text)</t></is></c>"
                }
                xml += "</row>"
            }
            try archive.add("xl/worksheets/sheet\(id).xml",xml+"</sheetData></worksheet>")
        }
        try archive.add("xl/workbook.xml",book+"</sheets></workbook>")
        try archive.add("xl/_rels/workbook.xml.rels",rels+"</Relationships>")
        return archive.finish()
    }
}
