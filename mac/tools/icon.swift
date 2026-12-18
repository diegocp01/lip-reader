import AppKit
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = base*scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        let bg = NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:191,yRadius:191)
        NSGradient(starting:NSColor(red:0.57,green:0.43,blue:1,alpha:1),ending:NSColor(red:0.26,green:0.14,blue:0.88,alpha:1))!.draw(in:bg, angle:-76)
        let mouth = NSBezierPath()
        mouth.move(to: NSPoint(x:210,y:516))
        mouth.curve(to: NSPoint(x:512,y:650), controlPoint1:NSPoint(x:374,y:667), controlPoint2:NSPoint(x:384,y:740))
        mouth.curve(to: NSPoint(x:814,y:516),controlPoint1:NSPoint(x:640,y:740),controlPoint2:NSPoint(x:650,y:667))
        mouth.curve(to: NSPoint(x:210,y:516),controlPoint1:NSPoint(x:640,y:255),controlPoint2:NSPoint(x:384,y:255))
        mouth.close()
        mouth.move(to:NSPoint(x:212,y:516))
        mouth.curve(to:NSPoint(x:512,y:495),controlPoint1:NSPoint(x:320,y:493),controlPoint2:NSPoint(x:376,y:559))
        mouth.curve(to:NSPoint(x:812,y:516),controlPoint1:NSPoint(x:648,y:559),controlPoint2:NSPoint(x:704,y:493))
        NSColor.white.setStroke()
        mouth.lineWidth = 54
        mouth.lineJoinStyle = .round
        mouth.stroke()
        let suffix = scale == 1 ? "" : "@2x"
        let file = ".cache/Hush.iconset/icon_\(base)x\(base)\(suffix).png"
        try bitmap.representation(using:.png, properties:[:])!.write(to:URL(fileURLWithPath:file))
    }
}
