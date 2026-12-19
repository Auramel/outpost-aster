// Build from arsenal/ with swift viewer/armory.swift
// Exo 2 and the wordmark come from the game. No external files or network required.
import AppKit
import CoreText
import ImageIO

let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let project = here.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("assets")
let assets = FileManager.default.fileExists(atPath:project.path) ? project : here.appendingPathComponent("base/assets")
let W: CGFloat = 3072, H: CGFloat = 2176
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data:nil, width:Int(W), height:Int(H), bitsPerComponent: 8, bytesPerRow:Int(W)*4,
                    space:rgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.interpolationQuality = .high
func color(_ hex:Int, _ alpha:CGFloat = 1) -> CGColor {
    return CGColor(colorSpace:rgb,components:[CGFloat(hex>>16)/255,CGFloat((hex>>8)&255)/255,CGFloat(hex&255)/255,alpha])!
}
func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat) -> CGRect {
    CGRect(x:x,y:H-y-h,width:w,height:h)
}
func fill(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ c:CGColor) {
    ctx.setFillColor(c)
    ctx.fill(rect(x,y,w,h))
}
let fontURL = assets.appendingPathComponent("ui/Exo2.ttf")
let descriptor = (CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL)! as NSArray)[0] as! CTFontDescriptor
@discardableResult
func type(_ word:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ weight:CGFloat,_ ink:CGColor,_ tracking:CGFloat=0,_ right:Bool=false) -> CGFloat {
    let desc = CTFontDescriptorCreateCopyWithVariation(descriptor,NSNumber(value:0x77676874),weight)
    let font = CTFontCreateWithFontDescriptor(desc,size,nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string:word,attributes:[
        .font:font,.foregroundColor:NSColor(cgColor:ink)!,.kern:tracking]))
    let width = CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil))
    ctx.textMatrix = .identity
    ctx.textPosition = CGPoint(x:x-(right ? width:0),y:H-y)
    CTLineDraw(line,ctx)
    return width
}
func glow(_ x:CGFloat, _ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ hex:Int,_ alpha:CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x:x,y:H-y)
    ctx.scaleBy(x:w,y:h)
    let gradient = CGGradient(colorsSpace:rgb,colors:[color(hex,alpha),color(hex,alpha*0.52),color(hex,0)] as CFArray, locations:[0,0.54,1])!
    ctx.drawRadialGradient(gradient,startCenter:.zero,startRadius:0,endCenter:.zero,endRadius:1,options:[])
    ctx.restoreGState()
}
let white = color(0xf4f8fa)
let typeColor = color(0xc8d7e2)
let accent = color(0xfbb36d)
let lineColor = color(0xb7d2e2,0.27)
let mark = color(0xe4f6fd,0.78)
let slots: [(String,String,String,CGFloat,CGFloat,CGFloat,CGFloat)] = [
    ("sniper","S-12 AP","Бронебойная винтовка",48,202,1488,660),
    ("launcher","RG-4","Гранатомёт",1536,202,1488,660),
    ("lmg","M-75","Ручной пулемёт",48,862,1488,660),
    ("shotgun","DK-12","Помповый дробовик",1536,862,1488,660),
    ("knife","K-9","Нож",48,1522,960,606),
    ("frag","F-3","Осколочная граната",1008,1522,528,606),
    ("pulse","P-8","Импульсная граната",1536,1522,528,606),
    ("repair","RM-4","Ремкомплект",2064,1522,960,606)
]
// Broad studio areas on a seamless graphite field.
fill(0,0,W,H,color(0x17232e))
glow(W/2,H*0.49,W*0.85,H*0.93,0x354956,0.48)
for (_,_,_,x,y,w,h) in slots {
    glow(x+w*0.50,y+h*0.42,w*0.70,h*0.58,0xaebeca,0.41)
}
for x in stride(from:48,to:Int(W)-47,by:24) {
    for y in stride(from:209,to:Int(H)-48,by:24) {
        fill(CGFloat(x),CGFloat(y),1.85,1.85,color(0xffffff,0.1))
    }
}
for y:CGFloat in [202,862,1522,2128] {
    fill(48,y,W-96,2,lineColor)
}
fill(1535,202,2,1320,lineColor)
for x:CGFloat in [1008,1536,2064] {
    fill(x-1,1522,2,606,lineColor)
}
func cross(_ x:CGFloat,_ y:CGFloat) {
    fill(x-10,y-1,20,2,mark)
    fill(x-1,y-10,2,20,mark)
}
cross(1536,202); cross(1536,862)
for x:CGFloat in [1008,1536,2064] {cross(x,1522);cross(x,2128)}
for y:CGFloat in [202,862,1522,2128] {cross(48,y);cross(W-48,y)}
let logo = NSImage(contentsOf:assets.appendingPathComponent("brand/outpost-aster.svg"))!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext:ctx,flipped:false)
logo.draw(in:rect(77,47,455,455*logo.size.height/logo.size.width))
NSGraphicsContext.restoreGraphicsState()
type("АРСЕНАЛ ОПЕРАТОРА",W-80,127,68,660,white,5,true)

func cutout(_ key:String) -> CGImage {
    let url = here.appendingPathComponent("export/\(key).png")
    guard let src = CGImageSourceCreateWithURL(url as CFURL,nil),
          let pic = CGImageSourceCreateImageAtIndex(src,0,nil) else {
        fatalError("Missing or unreadable render at \(url.path)")
    }
    let w = pic.width, h = pic.height
    let mask = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,
                        space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.alphaOnly.rawValue)!
    mask.draw(pic,in:CGRect(x:0,y:0,width:w,height:h))
    let bytes = mask.data!.assumingMemoryBound(to:UInt8.self)
    var minX=w, minY=h, maxX=0, maxY=0
    for y in 0..<h {
        for x in 0..<w where bytes[y*w+x] > 4 {
            minX = min(minX,x)
            maxX = max(maxX,x)
            minY = min(minY,y)
            maxY = max(maxY,y)
        }
    }
    return pic.cropping(to:CGRect(x:minX,y:minY,width:maxX-minX+1,height:maxY-minY+1))!
}
for (key,id,kind,x,y,w,h) in slots {
    autoreleasepool {
        let pic = cutout(key)
        let small = w < 1100
        let portrait = w < 600
        let boxH = h-(small ? 203:153)
        let size = min((w-(portrait ? 90:112))/CGFloat(pic.width),boxH/CGFloat(pic.height))
        let pw = CGFloat(pic.width)*size, ph = CGFloat(pic.height)*size
        let cx=x+w/2, cy=y+(h-(small ? 131:89))/2
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:1,height:-19),blur:27,color:color(0x020912,0.57))
        ctx.translateBy(x:cx,y:H-cy)
        if key == "knife" {ctx.rotate(by:.pi / 24)}
        ctx.draw(pic,in:CGRect(x:-pw/2,y:-ph/2,width:pw,height:ph))
        ctx.restoreGState()
        let baseline = y+h-49
        let tx = x+45
        if small {
            type(id,tx,baseline-45,49,735,accent,0.4)
            type(kind,tx,baseline,37,500,typeColor,0.25)
        } else {
            let advance = type(id,tx,baseline,53,735,accent,0.4)
            fill(tx+advance+28,baseline-35,2,38,lineColor)
            type(kind,tx+advance+58,baseline,41,500,typeColor,0.25)
        }
    }
}
let output = here.appendingPathComponent("Armory.png")
let dest = CGImageDestinationCreateWithURL(output as CFURL,"public.png" as CFString,1,nil)!
CGImageDestinationAddImage(dest,ctx.makeImage()!,nil)
if !CGImageDestinationFinalize(dest) {fatalError("Cannot write \(output.path)")}
print("Saved",output.path)
