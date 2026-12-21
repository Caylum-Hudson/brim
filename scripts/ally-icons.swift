// Run from the repository root with swift scripts/ally-icons.swift.
import AppKit

let assets = "mtmr-src/MTMR/Assets.xcassets"
let silhouette = "M5 70Q5 65 13 63Q24 60 24 49L24 35Q24 22 36 23Q48 24 57 19Q68 14 72 27L78 43Q82 52 92 49Q97 48 96 54C93 71 7 86 5 70Z"
let hat = silhouette + "M47 38a8 8 0 1 0 16 0a8 8 0 1 0 -16 0Z"
let icon = """
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 100 100">
  <defs><linearGradient id="mint" x2="0" y2="1">
    <stop stop-color="#baf8de"/><stop offset="1" stop-color="#4bc6ae"/>
  </linearGradient></defs>
  <rect x="1" y="1" width="98" height="98" rx="23" fill="url(#mint)" stroke="#000" stroke-opacity=".067"/>
  <rect x="2" y="2" width="96" height="96" rx="22" fill="none" stroke="white" stroke-opacity=".22"/>
  <path transform="translate(6 6) scale(.88)" fill-rule="evenodd" fill="#10252b" d="\(hat)"/>
</svg>
"""
try (icon + "\n").write(toFile:"docs/assets/studio.svg", atomically:true, encoding:.utf8)

func render(_ svg: String, size: Int, inset: CGFloat = 0, to file: String) throws {
    let image = NSImage(data: Data(svg.utf8))!
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:size, pixelsHigh:size,
        bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false,
        colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
    let bounds = NSRect(x:0,y:0,width:size,height:size)
    image.draw(in:bounds.insetBy(dx:inset,dy:inset))
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:file))
}
for size in [16,32,64,128,256,512,1024] {
    // Allow the same optical margin as other macOS Dock icons.
    try render(icon, size:size, inset:CGFloat(size)*0.09, to:"\(assets)/AppIcon.appiconset/logo-\(size).png")
}
// Give the eye a little more negative space at menu bar and widget sizes.
let smallHat = silhouette + "M44.5 38a10.5 10.5 0 1 0 21 0a10.5 10.5 0 1 0 -21 0Z"
let glyph = """
<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="2 2 96 96">
  <path fill="white" fill-rule="evenodd" d="\(smallHat)"/>
</svg>
"""
try render(glyph, size:96, to:"public/control-icons/notchProfile.png")
try render(glyph, size:48, to:"\(assets)/StatusImage.imageset/StatusImage.png")
