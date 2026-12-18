import Foundation
import CoreGraphics

// Sessions are used exclusively by one background extraction task. Each child
// receives pixels via stdin and emits JSON lines. No document path or server.
final class Worker {
    private let task=Process()
    private let input=Pipe(),output=Pipe()
    private var buffer=Data()
    private struct Raw:Decodable {
        var kind:String, text:String, polygon:[Double], confidence:Double?
    }
    convenience init(_ key:String,_ directory:URL, cpu:Bool=false) throws {
        try self.init(launching:key,directory,cpu:cpu)
        try waitUntilReady()
    }
    // Extraction registers the launched child for cancellation before the
    // blocking handshake. Standalone model checks use the ready initializer.
    init(launching key:String,_ directory:URL, cpu:Bool=false) throws {
        task.executableURL=Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("SodaraOCR")
        task.arguments=[key,directory.path,cpu ? "cpu":"auto"]
        task.standardInput=input; task.standardOutput=output;task.standardError=FileHandle.nullDevice
        try task.run()
    }
    func waitUntilReady() throws {
        guard try line()==Data("ready".utf8) else {throw Issue("模型无法加载，请校验文件，或改用 CPU。")}
    }
    func stop() {
        if task.isRunning {task.terminate()}
    }
    deinit {stop()}
    private func line() throws -> Data {
        while true {
            if let i=buffer.firstIndex(of:10) {
                let value=Data(buffer[..<i]);buffer.removeSubrange(...i)
                return value
            }
            let more=output.fileHandleForReading.availableData
            guard !more.isEmpty,buffer.count<32*1024*1024 else {throw Issue("推理进程已退出，请重试或切换 CPU。")}
            buffer.append(more)
        }
    }
    func read(_ page:CGImage,mode:String="page",region:CGRect?=nil) throws -> [Segment] {
        var image=page
        if let r=region {
            let rect=CGRect(x:r.minX*CGFloat(page.width),y:r.minY*CGFloat(page.height),width:r.width*CGFloat(page.width),height:r.height*CGFloat(page.height))
            guard rect.width>=8,rect.height>=8,let crop=page.cropping(to:rect) else {throw Issue("请框选更大的区域。")}
            image=crop
        }
        let w=image.width,h=image.height
        let ctx=try Input.context(w,h)
        ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        guard let pixels=ctx.data else {throw Issue("读取图像失败。")}
        let writer=input.fileHandleForWriting
        try writer.write(contentsOf:Data("\(w) \(h) \(mode)\n".utf8))
        try writer.write(contentsOf:Data(bytesNoCopy:pixels,count:w*h*4,deallocator:.none))
        withExtendedLifetime(ctx){}
        let response=try line()
        guard let raw=try? JSONDecoder().decode([Raw].self,from:response) else {throw Issue("推理未完成。请缩小识别区域或更换模型。")}
        return raw.map { block in
            var polygon=block.polygon
            if let r=region {
                for i in polygon.indices {
                    polygon[i] = i%2==0 ? Double(r.minX)+polygon[i]*Double(r.width) : Double(r.minY)+polygon[i]*Double(r.height)
                }
            }
            return Segment(block.text,kind:block.kind,polygon:polygon,confidence:block.confidence)
        }
    }
}
