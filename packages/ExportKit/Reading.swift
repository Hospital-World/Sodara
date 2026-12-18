import AppKit
import CoreText

extension ResultFile {
    func readingPDF() throws -> Data {
        let bytes=NSMutableData()
        var media=CGRect(x:0,y:0,width:595,height:842)
        guard let target=CGDataConsumer(data:bytes),
              let context=CGContext(consumer:target,mediaBox:&media,nil) else {throw Issue("无法创建 PDF。")}
        let style=NSMutableParagraphStyle()
        style.lineSpacing=5
        style.paragraphSpacing=5
        style.lineBreakMode = .byWordWrapping
        let path=CGPath(rect:media.insetBy(dx:48,dy:54),transform:nil)
        for page in pages {
            let attributed=NSAttributedString(string:page.text.isEmpty ? " ":page.text,
                    attributes:[.font:NSFont(name:"PingFangSC-Regular",size:12) ?? NSFont.systemFont(ofSize:12),.paragraphStyle:style])
            let setter=CTFramesetterCreateWithAttributedString(attributed)
            var start=0
            while start<attributed.length {
                let frame=CTFramesetterCreateFrame(setter,CFRange(location:start,length:0),path,nil)
                let length=CTFrameGetVisibleStringRange(frame).length
                guard length>0 else {throw Issue("无法将本页排入 PDF，请改用其他格式。")}
                context.beginPDFPage(nil)
                context.textMatrix = .identity
                CTFrameDraw(frame,context)
                context.endPDFPage()
                start+=length
            }
        }
        context.closePDF()
        return bytes as Data
    }

    var html: String {
        let content=pages.map { page in
            let blocks = page.error == nil ? page.blocks : [Segment(page.text)]
            let body=blocks.map { block -> String in
                if let grid=block.grid {
                    return "<table>"+grid.map{ row in
                        "<tr>"+row.map{"<td>\($0.xmlText)</td>"}.joined()+"</tr>"
                    }.joined()+"</table>"
                }
                let tag=block.kind.contains("title") ? "h2":"p"
                return "<\(tag)>\(block.text.xmlText)</\(tag)>"
            }.joined(separator:"\n")
            return "<section><small>第 \(page.number) 页</small>\n\(body)</section>"
        }.joined(separator:"\n")
        return """
        <!doctype html><html lang="zh-CN"><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(safeName.xmlText)</title>
        <style>body{font:16px/1.7 system-ui;color:#173142;margin:3em auto;padding:0 5%;max-width:46em}
        small{color:#136585}p,td,h2{white-space:pre-wrap;overflow-wrap:anywhere}
        section+section{page-break-before:always;margin-top:3em;border-top:1px solid #cce2ec;padding-top:1em}
        table{border-collapse:collapse}td{border:1px solid #cce2ec;padding:.45em .9em}</style>
        <body>\(content)</body></html>
        """
    }
}
