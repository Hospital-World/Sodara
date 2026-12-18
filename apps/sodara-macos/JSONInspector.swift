import SwiftUI
import AppKit

// Build a valid one-page ResultFile. Keep UTF-16 ranges during serialization
// so repeated lines, emoji, and edits still resolve to the same block UUID.
struct PageJSON {
    struct Entry {
        let id:UUID
        let range:NSRange
        let text:NSRange
    }
    let string:String
    let entries:[Entry]
    init(name:String,page:Sheet) throws {
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.withoutEscapingSlashes,.sortedKeys]
        func value<T:Encodable>(_ input:T) throws ->String {
            String(decoding:try encoder.encode(input),as:UTF8.self)
        }
        let output=NSMutableString()
        var index=[Entry]()
        output.append("{\n  \"schemaVersion\": 1,\n  \"name\": \(try value(name)),\n  \"pages\": [{\n")
        output.append("    \"number\": \(page.number), \"width\": \(page.width), \"height\": \(page.height),\n")
        output.append("    \"rotation\": \(page.rotation), \"method\": \(try value(page.method)),\n")
        if let error=page.error {output.append("    \"error\": \(try value(error)),\n")}
        output.append("    \"blocks\": [\n")
        for (i,block) in page.blocks.enumerated() {
            let start=output.length
            output.append("      {\n        \"text\": ")
            let textStart=output.length
            output.append(try value(block.text))
            let text=NSRange(location:textStart,length:output.length-textStart)
            output.append(",\n        \"original\": \(try value(block.original)),\n        \"kind\": \(try value(block.kind)),")
            if let score=block.confidence {output.append(" \"confidence\": \(try value(score)),")}
            if block.polygon.count==8 {
                let coordinates=try block.polygon.map {try value($0)}
                output.append("\n        \"polygon\": [\n          "+coordinates.prefix(4).joined(separator:", ")+",\n          "+coordinates.suffix(4).joined(separator:", ")+"\n        ],")
            } else {output.append("\n        \"polygon\": [],")}
            if let grid=block.grid {output.append("\n        \"grid\": \(try value(grid)),")}
            if let latex=block.latex {output.append("\n        \"latex\": \(try value(latex)),")}
            if let model=block.model {output.append("\n        \"model\": \(try value(model)),")}
            output.append("\n        \"id\": \(try value(block.id))\n      }")
            index.append(Entry(id:block.id,range:NSRange(location:start,length:output.length-start),text:text))
            output.append(i+1<page.blocks.count ? ",\n":"\n")
        }
        output.append("    ]\n  }]\n}")
        string=output as String
        entries=index
    }
    func block(at offset:Int)->UUID? {
        entries.first{NSLocationInRange(offset,$0.range)}?.id
    }
}

final class LinkedTextView:NSTextView {
    var selectBlock:((UUID)->Void)?
    var document:PageJSON?
    var highlighted:PageJSON.Entry?
    var clicked:UUID?
    override func mouseDown(with event:NSEvent) {
        let point=convert(event.locationInWindow,from:nil)
        let offset=characterIndexForInsertion(at:point)
        if let id=document?.block(at:offset) {
            clicked=id
            selectBlock?(id)
        }
        super.mouseDown(with:event)
    }
    func display(_ json:PageJSON?) {
        document=json
        highlighted=nil
        clicked=nil
        let paragraph=NSMutableParagraphStyle()
        paragraph.lineSpacing=2
        paragraph.headIndent=48
        let body=NSMutableAttributedString(string:json?.string ?? "无法生成本页 JSON。",attributes:[
            .font:NSFont.monospacedSystemFont(ofSize:12,weight:.regular),.paragraphStyle:paragraph,
            .foregroundColor:NSColor(Palette.ink)])
        for entry in json?.entries ?? [] {
            body.addAttributes([.foregroundColor:NSColor(Palette.syntax),.font:NSFont.monospacedSystemFont(ofSize:13,weight:.medium)],range:entry.text)
        }
        textStorage?.setAttributedString(body)
    }
    func focus(_ id:UUID?) {
        defer {clicked=nil}
        guard highlighted?.id != id else {return}
        if let old=highlighted {layoutManager?.removeTemporaryAttribute(.backgroundColor,forCharacterRange:old.range)}
        highlighted=document?.entries.first(where:{$0.id==id})
        if let entry=highlighted {
            layoutManager?.addTemporaryAttribute(.backgroundColor,value:NSColor(Palette.highlightFill),forCharacterRange:entry.range)
            if clicked != id {
                setSelectedRange(NSRange(location:entry.text.location,length:0))
                scrollRangeToVisible(NSRange(location:entry.text.location,length:1))
            }
        }
    }
}

struct JSONInspector:NSViewRepresentable {
    let json:PageJSON?
    @Binding var focused:UUID?
    func makeNSView(context:Context)->NSScrollView {
        let scroll=NSScrollView()
        scroll.hasVerticalScroller=true
        scroll.drawsBackground=false
        let view=LinkedTextView(frame:scroll.contentView.bounds)
        view.isEditable=false
        view.isSelectable=true
        view.drawsBackground=false
        view.isHorizontallyResizable=false
        view.isVerticallyResizable=true
        view.minSize=NSSize(width:0,height:0)
        view.maxSize=NSSize(width:CGFloat.greatestFiniteMagnitude,height:CGFloat.greatestFiniteMagnitude)
        view.autoresizingMask=[.width]
        view.textContainerInset=NSSize(width:10,height:12)
        view.textContainer?.widthTracksTextView=true
        view.textContainer?.containerSize=NSSize(width:max(1,scroll.contentSize.width-20),height:CGFloat.greatestFiniteMagnitude)
        scroll.documentView=view
        return scroll
    }
    func updateNSView(_ scroll:NSScrollView,context:Context) {
        guard let view=scroll.documentView as? LinkedTextView else {return}
        view.selectBlock={id in focused=id}
        if view.document?.string != json?.string || view.document == nil {view.display(json)}
        view.focus(focused)
    }
}
