import AppKit
import PDFKit
import ImageIO
import UniformTypeIdentifiers

enum Input {
    static let supported = ["pdf","docx","jpg","jpeg","png","tiff","tif","heic","bmp","webp","json"]
    static var types:[UTType] {supported.compactMap {UTType(filenameExtension:$0)}}
    static func data(_ url:URL) throws -> Data {
        let info = try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
        guard url.isFileURL,info.isRegularFile==true,let length=info.fileSize,length>0,length<=50*1024*1024 else {
            throw Issue("请选择不超过 50 MB 的非空文件。")
        }
        return try Data(contentsOf:url)
    }

    case pdf(PDFDocument,Data? = nil)
    case images(CGImageSource,Int,Data)
    case word(WordBody)
    case detached

    static func open(_ bytes:Data, ext:String, password:String = "") throws -> Input {
        guard bytes.count <= 50*1024*1024 else {throw Issue("单个文件不能超过 50 MB。")}
        if ext=="pdf" {
            guard let pdf=PDFDocument(data:bytes) else {throw Issue("无法读取 PDF。")}
            if pdf.isLocked && !pdf.unlock(withPassword:password) {throw Issue("PDF 密码不正确。")}
            guard (1...100).contains(pdf.pageCount) else {throw Issue("PDF 须包含 1 到 100 页。")}
            return .pdf(pdf,pdf.isEncrypted ? nil:bytes)
        }
        if ext=="docx" {return .word(try WordBody(data:bytes))}
        guard let source=CGImageSourceCreateWithData(bytes as CFData,nil) else {throw Issue("无法解码图片，请检查文件格式。")}
        let count=CGImageSourceGetCount(source)
        guard (1...100).contains(count) else {throw Issue("图片最多支持 100 帧。")}
        return .images(source,count,bytes)
    }
    // Keep the original encoded bytes (copy-on-write). PDFKit and ImageIO
    // objects belong to a single lane. Never persist an unlock password.
    var parallelReadable:Bool {
        if case .pdf(_,nil)=self {return false}
        return true
    }
    func independentReader() throws -> Input {
        switch self {
        case .pdf(_,let data?):
            guard let doc=PDFDocument(data:data),!doc.isLocked else {throw Issue("无法打开 PDF 副本。")}
            return .pdf(doc,data)
        case .images(_,let count,let data):
            guard let source=CGImageSourceCreateWithData(data as CFData,nil) else {throw Issue("无法读取图片副本。")}
            return .images(source,count,data)
        default:return self
        }
    }
    var count:Int {
        switch self {
        case .pdf(let pdf,_):return pdf.pageCount
        case .images(_,let n,_):return n
        case .word(let doc):return doc.images.count + (doc.blocks.isEmpty ? 0:1)
        case .detached:return 0
        }
    }
    func body(_ n:Int) -> [Segment]? {
        if case .word(let doc)=self,n==1,!doc.blocks.isEmpty { return doc.blocks }
        return nil
    }
    func layer(_ n:Int) -> [Segment]? {
        guard case .pdf(let doc,_)=self,let p=doc.page(at:n-1),
              let s=p.string?.trimmingCharacters(in:.whitespacesAndNewlines),
              !s.isEmpty,!s.contains("\u{fffd}"),s.count<500000 else {return nil}
        let frame=p.bounds(for:.cropBox)
        guard frame.width>0,frame.height>0 else {return nil}
        if s.count < 64, let ref=p.pageRef, let dictionary=ref.dictionary {
            var resources:CGPDFDictionaryRef?, objects:CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(dictionary,"Resources",&resources),let res=resources,
               CGPDFDictionaryGetDictionary(res,"XObject",&objects),let items=objects,CGPDFDictionaryGetCount(items)>0 {return nil}
        }
        guard let selection=p.selection(for:frame) else {return [Segment(s)]}
        let lines=selection.selectionsByLine().compactMap { line -> Segment? in
            guard let text=line.string?.trimmingCharacters(in:.whitespacesAndNewlines),!text.isEmpty else {return nil}
            let r=line.bounds(for:p).intersection(frame)
            if r.isNull || p.rotation != 0 {return Segment(text)}
            let x=Double((r.minX-frame.minX)/frame.width),y=Double((frame.maxY-r.maxY)/frame.height)
            let b=x+Double(r.width/frame.width),d=y+Double(r.height/frame.height)
            return Segment(text,polygon:[x,y,b,y,b,d,x,d].map{min(1,max(0,$0))})
        }
        return lines.isEmpty ? [Segment(s)] : lines
    }
    func render(_ n:Int, limit:Int=2600,rotation:Int=0) throws -> CGImage {
        guard n>0,n<=count else {throw Issue("请先关联原件。")}
        let image:CGImage
        switch self {
        case .pdf(let doc,_):
            guard let page=doc.page(at:n-1),let ref=page.pageRef else {throw Issue("PDF 页面无法读取。")}
            let box=ref.getBoxRect(.cropBox)
            let side=max(box.width,box.height)
            guard side.isFinite,side>0,min(box.width,box.height)>0 else {throw Issue("PDF 页尺寸无效。")}
            let scale=CGFloat(limit)/side
            let swap=abs(ref.rotationAngle)%180==90
            let w=max(1,Int((swap ? box.height : box.width)*scale)),h=max(1,Int((swap ? box.width : box.height)*scale))
            let context=try Self.context(w,h)
            // Core Graphics can center a PDF at its original size when the target
            // is larger. Apply the pixel scaling separately from crop and rotation.
            let rect=CGRect(x:0,y:0,width:swap ? box.height : box.width,height:swap ? box.width : box.height)
            context.scaleBy(x:CGFloat(w)/rect.width,y:CGFloat(h)/rect.height)
            context.concatenate(ref.getDrawingTransform(.cropBox,rect:rect,rotate:0,preserveAspectRatio:true))
            context.drawPDFPage(ref)
            guard let cg=context.makeImage() else {throw Issue("PDF 页面渲染失败。")}
            image=cg
        case .word(let doc):
            let data=doc.images[n-(doc.blocks.isEmpty ? 1:2)]
            guard let source=CGImageSourceCreateWithData(data as CFData,nil) else {throw Issue("Word 内嵌图片格式不支持。")}
            image=try Self.thumbnail(source,0,limit)
        case .images(let source,_,_):image=try Self.thumbnail(source,n-1,limit)
        case .detached:throw Issue("请先关联原件。")
        }
        return try Self.rotated(image,by:rotation)
    }
    static func rotated(_ image:CGImage,by rotation:Int) throws -> CGImage {
        guard rotation != 0 else {return image}
        let w=rotation%180==0 ? image.width:image.height,h=rotation%180==0 ? image.height:image.width
        let ctx=try Self.context(w,h)
        ctx.translateBy(x:CGFloat(w)/2,y:CGFloat(h)/2)
        ctx.rotate(by:-CGFloat(rotation)*CGFloat.pi/180)
        ctx.draw(image,in:CGRect(x:-CGFloat(image.width)/2,y:-CGFloat(image.height)/2,width:CGFloat(image.width),height:CGFloat(image.height)))
        guard let cg=ctx.makeImage() else {throw Issue("旋转失败。")}
        return cg
    }
    static func thumbnail(_ source:CGImageSource,_ index:Int,_ limit:Int) throws -> CGImage {
        let opts:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,
                                kCGImageSourceThumbnailMaxPixelSize:limit,kCGImageSourceShouldCacheImmediately:true]
        guard let image=CGImageSourceCreateThumbnailAtIndex(source,index,opts as CFDictionary) else {throw Issue("图片解码失败。")}
        return image
    }
    static func context(_ w:Int,_ h:Int) throws -> CGContext {
        guard let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {throw Issue("图像内存不足。")}
        ctx.setFillColor(gray:1,alpha:1)
        ctx.fill(CGRect(x:0,y:0,width:w,height:h))
        return ctx
    }
}
