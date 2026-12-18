import AppKit

let args = CommandLine.arguments
let dir = URL(fileURLWithPath:args[1])
let version = args[2]
let local = args[3] == "local"
let w = 700, h = 480
let ink = NSColor(srgbRed:0.09,green:0.14,blue:0.18,alpha:1)
let subtle = NSColor(srgbRed:0.28,green:0.36,blue:0.4,alpha:1)
let teal = NSColor(srgbRed:0.0,green:0.44,blue:0.42,alpha:1)
func type(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ weight:NSFont.Weight,_ color:NSColor,_ align:CGFloat=0) {
    let a = NSAttributedString(string:s,attributes:[.foregroundColor:color,.font:NSFont.systemFont(ofSize:size,weight:weight)])
    a.draw(at:NSPoint(x:x-a.size().width*align,y:CGFloat(h)-y-a.size().height/2))
}
func render(_ scale:Int,preview:Bool) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w*scale,pixelsHigh:h*scale,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    rep.size = NSSize(width:w,height:h)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)!
    NSColor(srgbRed:0.975,green:0.99,blue:0.995,alpha:1).setFill()
    NSRect(x:0,y:0,width:w,height:h).fill()
    func glow(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ color:NSColor){
        NSGradient(starting:color,ending:color.withAlphaComponent(0))!.draw(fromCenter:NSPoint(x:x,y:y),radius:0,toCenter:NSPoint(x:x,y:y),radius:r,options:[])
    }
    glow(665,415,365,NSColor(srgbRed:0.65,green:0.9,blue:0.99,alpha:0.68))
    glow(20,185,325,NSColor(srgbRed:0.59,green:0.94,blue:0.86,alpha:0.52))
    // Fine contours fold behind the draggable Finder icons.
    for i in 0..<38 {
        let t=CGFloat(i)/37
        let p=NSBezierPath()
        p.move(to:NSPoint(x:-10,y:125+t*122))
        p.curve(to:NSPoint(x:710,y:455-t*152),controlPoint1:NSPoint(x:238,y:360-t*85),controlPoint2:NSPoint(x:446,y:87+t*266))
        NSColor(srgbRed:0.14,green:0.58,blue:0.67,alpha:0.12-0.07*t).setStroke()
        p.lineWidth=0.55
        p.stroke()
    }
    type("Sodara",38,37,21,.bold,ink)
    type(version,662,37,13,.medium,subtle,1)
    type("安装 Sodara",350,91,31,.semibold,ink,0.5)
    type("将左侧图标拖入右侧的「应用程序」文件夹",350,130,15,.regular,subtle,0.5)
    let arrow=NSBezierPath()
    arrow.move(to:NSPoint(x:313,y:267))
    arrow.line(to:NSPoint(x:387,y:267))
    arrow.move(to:NSPoint(x:374,y:280))
    arrow.line(to:NSPoint(x:387,y:267))
    arrow.line(to:NSPoint(x:374,y:254))
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.lineWidth=3.5
    teal.setStroke()
    arrow.stroke()
    NSColor.white.withAlphaComponent(0.82).setFill()
    NSBezierPath(roundedRect:NSRect(x:33,y:19,width:634,height:139),xRadius:21,yRadius:21).fill()
    type("第一次使用？",208,359,17,.semibold,ink)
    type("双击左侧说明，了解安装步骤和系统安全提示。",208,390,14,.regular,subtle)
    type("Apple Silicon    ·    macOS 14.4+    ·    内置 Small 离线模型",208,422,12,.medium,teal)
    if preview {
        for (path,name,x,y) in [("Sodara.app","Sodara",186,213),("/Applications","应用程序",514,213),("首次安装说明.rtf","首次安装说明",119,375)] {
            let icon=NSWorkspace.shared.icon(forFile:path.hasPrefix("/") ? path : dir.appendingPathComponent(path).path)
            icon.draw(in:NSRect(x:x-42,y:h-y-42,width:84,height:84))
            type(name,CGFloat(x),CGFloat(y+55),13,.medium,ink,0.5)
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    let name=preview ? "preview.png" : ".background/art"+(scale==1 ? "" : "@2x")+".png"
    try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name))
}
if args.contains("--preview") {
    try render(2,preview:true)
} else {
    try render(1,preview:false)
    try render(2,preview:false)
    let guide=NSMutableAttributedString()
    func line(_ text:String,_ size:CGFloat=14,_ bold:Bool=false) {
        let p=NSMutableParagraphStyle()
        p.paragraphSpacing=10
        p.lineSpacing=4
        guide.append(NSAttributedString(string:text+"\n",attributes:[.font:NSFont.systemFont(ofSize:size,weight:bold ? .bold : .regular),.paragraphStyle:p]))
    }
    line("Sodara    /    首次安装说明",23,true)
    line(version+"    ·    Apple Silicon    ·    macOS 14.4 或更高版本")
    if local { line("开发者体验包使用本地临时签名，未经过 Apple 公证。请从可信渠道获取，并与发布者提供的 SHA-256 核对。",14,true) }
    line("01    安装与升级",17,true)
    line("如已安装旧版，请先导出需要保留的结果，再退出 Sodara。将 Sodara 拖入「应用程序」，升级时选择「替换」。复制完成后推出磁盘映像，从「应用程序」打开 Sodara。")
    line("02    如果系统阻止打开",17,true)
    line("仅在确认来源可靠、校验值一致且系统只提示无法验证开发者或无法检查软件时，尝试打开一次，再到「系统设置」→「隐私与安全性」的「安全性」区域，找到 Sodara，按提示选择「打开」或「仍要打开」。受管理设备请联系管理员。")
    line("若提示已损坏、会损害电脑，或校验值不一致，请停止安装并联系发布者。无需关闭系统安全保护。")
    line("03    提取第一份文档",17,true)
    line("拖入 PDF、DOCX 或图片，也可以按 ⌘O。内置 Small 可离线使用。首次测速使用本机生成的样本。其他模型按需联网下载。")
    line("退出前请导出需要保留的结果。JSON 可能包含校对前的原文，分享前请检查。")
    line("Apple 支持    https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac",12)
    try guide.data(from:NSRange(location:0,length:guide.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.rtf]).write(to:dir.appendingPathComponent("首次安装说明.rtf"))
}
