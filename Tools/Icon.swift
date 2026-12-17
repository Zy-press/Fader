import Foundation
import CoreGraphics
import ImageIO

let rgb = CGColorSpaceCreateDeviceRGB()
func color(_ r:Double,_ g:Double,_ b:Double,_ a:Double=1)->CGColor { CGColor(red:r,green:g,blue:b,alpha:a) }
func icon(_ n:Int,_ file:String) {
    let c = CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:0,space:rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
    let s = CGPath(roundedRect:CGRect(x:101,y:101,width:822,height:822),cornerWidth:188,cornerHeight:188,transform:nil)
    c.saveGState()
    c.setShadow(offset:CGSize(width:0,height:-16),blur:30,color:color(0,0.12,0.32,0.32))
    c.setFillColor(color(0.09,0.36,0.83))
    c.addPath(s); c.fillPath()
    c.restoreGState()
    c.addPath(s); c.clip()
    func gradient(_ colors:[CGColor],_ start:CGPoint,_ end:CGPoint){
        let g=CGGradient(colorsSpace:rgb,colors:colors as CFArray,locations:nil)!
        c.drawLinearGradient(g,start:start,end:end,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    }
    gradient([color(0.12,0.14,0.68),color(0.05,0.49,0.99),color(0.12,0.92,0.88)],CGPoint(x:256,y:120),CGPoint(x:730,y:923))
    c.saveGState()
    c.addEllipse(in:CGRect(x:-180,y:450,width:1300,height:1140)); c.clip()
    gradient([color(1,1,1,0.2),color(1,1,1,0)],CGPoint(x:480,y:450),CGPoint(x:520,y:890))
    c.restoreGState()
    c.addPath(s); c.setStrokeColor(color(1,1,1,0.46)); c.setLineWidth(14); c.strokePath()
    for (x,y) in [(315.0,424.0),(512.0,635.0),(709.0,505.0)] {
        c.setLineWidth(43); c.setLineCap(.round)
        c.setStrokeColor(color(0,0.15,0.48,0.36))
        c.move(to:CGPoint(x:x,y:290)); c.addLine(to:CGPoint(x:x,y:734)); c.strokePath()
        c.setStrokeColor(color(0.89,1,1,0.98))
        c.move(to:CGPoint(x:x,y:290)); c.addLine(to:CGPoint(x:x,y:y)); c.strokePath()
        c.saveGState()
        c.setShadow(offset:CGSize(width:0,height:-9),blur:14,color:color(0.05,0.15,0.45,0.44))
        c.setFillColor(color(1,1,1)); c.fillEllipse(in:CGRect(x:x-70,y:y-70,width:140,height:140))
        c.restoreGState()
    }
    let url=URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent(file+".png")
    let dest=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dest,c.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(dest))
}
for size in [16,32,128,256,512] {
    icon(size,"icon_\(size)x\(size)")
    icon(size*2,"icon_\(size)x\(size)@2x")
}
// Big-endian ICNS chunks. Use the existing PNG representations directly.
func be(_ x:Int)->Data { var v=UInt32(x).bigEndian;return withUnsafeBytes(of:&v){Data($0)} }
let folder=URL(fileURLWithPath:CommandLine.arguments[1])
var chunks=Data()
for (code,size) in [("icp4","16x16"),("ic11","16x16@2x"),("icp5","32x32"),("ic12","32x32@2x"),("ic07","128x128"),("ic13","128x128@2x"),("ic08","256x256"),("ic14","256x256@2x"),("ic09","512x512"),("ic10","512x512@2x")] {
    let png=try Data(contentsOf:folder.appendingPathComponent("icon_"+size+".png"))
    chunks += Data(code.utf8) + be(png.count+8) + png
}
try (Data("icns".utf8)+be(chunks.count+8)+chunks).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
