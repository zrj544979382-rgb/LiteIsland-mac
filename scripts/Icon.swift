import AppKit
let folder=URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
func color(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat,_ a:CGFloat=1)->NSColor {
    NSColor(srgbRed:r,green:g,blue:b,alpha:a)
}
func draw(){
    let tile=NSBezierPath(roundedRect:NSRect(x:84,y:84,width:856,height:856),xRadius:195,yRadius:195)
    NSGradient(colors:[color(0.13,0.35,0.84),color(0.24,0.76,0.88),color(0.63,0.98,0.81)])!.draw(in:tile,angle:62)
    NSColor.white.withAlphaComponent(0.62).setStroke()
    tile.lineWidth=5
    tile.stroke()
    let island=NSBezierPath(roundedRect:NSRect(x:202,y:336,width:620,height:352),xRadius:176,yRadius:176)
    let shadow=NSShadow()
    shadow.shadowColor=color(0.02,0.2,0.45,0.33)
    shadow.shadowOffset=NSSize(width:0,height:-24)
    shadow.shadowBlurRadius=36
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    color(0.06,0.15,0.26).setFill()
    island.fill()
    NSGraphicsContext.restoreGraphicsState()
    color(1,1,1,0.6).setStroke()
    island.lineWidth=6
    island.stroke()
    let check=NSBezierPath()
    check.move(to:NSPoint(x:315,y:509))
    check.line(to:NSPoint(x:391,y:435))
    check.line(to:NSPoint(x:541,y:585))
    check.lineCapStyle = .round
    check.lineJoinStyle = .round
    check.lineWidth=51
    color(0.49,1,0.82).setStroke()
    check.stroke()
    NSColor.white.setFill()
    NSBezierPath(ovalIn:NSRect(x:630,y:462,width:100,height:100)).fill()
}
for side in [16,32,128,256,512] {
    for scale in 1...2 {
        let size=side*scale
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,
            samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
        NSGraphicsContext.current?.cgContext.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let name="icon_\(side)x\(side)"+(scale==1 ? "":"@2x")+".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name))
    }
}
