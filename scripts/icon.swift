import AppKit

// Sodara's folded S. Coordinates are drawn from the top left on a transparent
// artboard. Render every scale from the path to preserve the small-size edges.
let folder=URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)

func drawMark(_ cg: CGContext, pixels:Int, template:Bool = false) {
    cg.translateBy(x:0,y:CGFloat(pixels))
    cg.scaleBy(x:CGFloat(pixels)/1024,y:-CGFloat(pixels)/1024)
    let shape = CGMutablePath()
    shape.move(to:CGPoint(x:887,y:92))
    shape.addLine(to:CGPoint(x:382,y:92))
    shape.addCurve(to:CGPoint(x:256,y:546),control1:CGPoint(x:106,y:92),control2:CGPoint(x:33,y:429))
    shape.addLine(to:CGPoint(x:658,y:747))
    shape.addQuadCurve(to:CGPoint(x:608,y:753),control:CGPoint(x:639,y:753))
    shape.addLine(to:CGPoint(x:288,y:753))
    shape.addQuadCurve(to:CGPoint(x:244,y:772),control:CGPoint(x:261,y:753))
    shape.addLine(to:CGPoint(x:110,y:901))
    shape.addQuadCurve(to:CGPoint(x:137,y:932),control:CGPoint(x:79,y:932))
    shape.addLine(to:CGPoint(x:642,y:932))
    shape.addCurve(to:CGPoint(x:768,y:478),control1:CGPoint(x:918,y:932),control2:CGPoint(x:991,y:595))
    shape.addLine(to:CGPoint(x:366,y:277))
    shape.addQuadCurve(to:CGPoint(x:416,y:271),control:CGPoint(x:385,y:271))
    shape.addLine(to:CGPoint(x:736,y:271))
    shape.addQuadCurve(to:CGPoint(x:780,y:252),control:CGPoint(x:763,y:271))
    shape.addLine(to:CGPoint(x:914,y:123))
    shape.addQuadCurve(to:CGPoint(x:887,y:92),control:CGPoint(x:945,y:92))
    shape.closeSubpath()
    if template {
        cg.addPath(shape)
        cg.setFillColor(CGColor(gray:0,alpha:1))
        cg.fillPath()
        return
    }
    cg.saveGState()
    cg.addPath(shape)
    cg.clip()
    func shade(_ colors:[CGFloat],_ start:CGPoint,_ end:CGPoint) {
        let grays=colors.map {CGColor(gray:$0,alpha:1)} as CFArray
        cg.drawLinearGradient(CGGradient(colorsSpace:CGColorSpaceCreateDeviceGray(),colors:grays,locations:nil)!,
                              start:start,end:end,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    }
    shade([0.33,0.085,0.19],CGPoint(x:220,y:150),CGPoint(x:780,y:865))
    for _ in 0..<2 {
        cg.saveGState()
        let fold=CGMutablePath()
        fold.move(to:CGPoint(x:54,y:0));fold.addLine(to:CGPoint(x:980,y:0))
        fold.addLine(to:CGPoint(x:980,y:420));fold.addLine(to:CGPoint(x:366,y:277))
        fold.addCurve(to:CGPoint(x:183,y:130),control1:CGPoint(x:262,y:225),control2:CGPoint(x:190,y:192))
        fold.addLine(to:CGPoint(x:130,y:90));fold.closeSubpath()
        cg.addPath(fold);cg.clip()
        shade([0.04,0.48,0.19],CGPoint(x:312,y:276),CGPoint(x:790,y:70))
        cg.restoreGState()
        cg.translateBy(x:1024,y:1024)
        cg.rotate(by:.pi)
    }
    cg.restoreGState()
    cg.addPath(shape)
    cg.setStrokeColor(CGColor(gray:1,alpha:0.34))
    cg.setLineWidth(pixels<48 ? 12:3)
    cg.strokePath()
}

for side in [16,18,32,128,256,512] {
    for scale in 1...2 {
        let n=side*scale
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,
            hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context=NSGraphicsContext(bitmapImageRep:rep)!
        let cg=context.cgContext
        cg.clear(CGRect(x:0,y:0,width:n,height:n))
        drawMark(cg,pixels:n,template:side==18)
        context.flushGraphics()
        let suffix=scale==2 ? "@2x":""
        let file = side==18
            ? folder.deletingLastPathComponent().appendingPathComponent("SodaraMenuTemplate\(suffix).png")
            : folder.appendingPathComponent("icon_\(side)x\(side)\(suffix).png")
        try rep.representation(using:.png,properties:[:])!.write(to:file)
    }
}
