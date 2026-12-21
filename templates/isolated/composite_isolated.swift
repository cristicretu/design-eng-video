import Cocoa
import CoreGraphics
import Foundation

// Native Swift 4x Retina (2560x1440) Pure-White / Pure-Black Isolated Component Compositor.
// Zero window chrome, zero borders, zero captions — crisp proportional macOS pointer + exact cyclical loop.
//
// Usage:
//   swiftc -O composite_isolated.swift -o composite_isolated -framework Cocoa -framework CoreGraphics
//   ./composite_isolated <frames_dir> <events.json> [--loop-fade 0] [--no-cursor] | ffmpeg ...

let OUT_W = 2560
let OUT_H = 1440
let STRIDE = OUT_W * 4

struct EventsFile: Decodable {
    let w: Double
    let h: Double
    let total: Int
    let draw_cursor: Bool?
    let loop_fade: Int?
    let frames: [[Double]] // [x, y, down]
}

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: composite_isolated <frames_dir> <events.json> [--loop-fade N] [--no-cursor]\n", stderr)
    exit(2)
}

var framesDir = CommandLine.arguments[1]
while framesDir.count > 1 && framesDir.hasSuffix("/") { framesDir.removeLast() }
let eventsPath = CommandLine.arguments[2]
var cliLoopFade: Int? = nil
var cliNoCursor = false
var ai = 3
while ai < CommandLine.arguments.count {
    let arg = CommandLine.arguments[ai]
    if arg == "--loop-fade" && ai + 1 < CommandLine.arguments.count {
        cliLoopFade = Int(CommandLine.arguments[ai + 1])
        ai += 2
    } else if arg == "--no-cursor" {
        cliNoCursor = true
        ai += 1
    } else {
        ai += 1
    }
}

func loadCGImage(_ path: String) -> CGImage? {
    let url = URL(fileURLWithPath: path)
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

func smoothstep(_ t: Double) -> Double {
    let u = max(0.0, min(1.0, t))
    return u * u * (3.0 - 2.0 * u)
}

struct Spring1D {
    var x: Double
    var v: Double = 0
    mutating func step(target: Double, omega: Double, dt: Double) {
        let sub = 4
        let h = dt / Double(sub)
        for _ in 0..<sub {
            let f = -omega * omega * (x - target) - 2.0 * omega * v
            v += f * h
            x += v * h
        }
    }
}

func drawMacPointer(_ ctx: CGContext, atTopLeft pt: CGPoint, press: Double, scaleBase: Double) {
    let s = CGFloat(scaleBase * (1.0 - 0.10 * press))
    let cx = pt.x
    let cy = CGFloat(OUT_H) - pt.y
    ctx.saveGState()
    ctx.translateBy(x: cx, y: cy)
    ctx.scaleBy(x: s, y: s)

    let p = CGMutablePath()
    p.move(to: CGPoint(x: 0.0, y: 0.0))
    p.addLine(to: CGPoint(x: 0.0, y: -17.2))
    p.addLine(to: CGPoint(x: 4.3, y: -13.1))
    p.addLine(to: CGPoint(x: 7.4, y: -20.2))
    p.addLine(to: CGPoint(x: 10.1, y: -19.0))
    p.addLine(to: CGPoint(x: 7.1, y: -12.0))
    p.addLine(to: CGPoint(x: 12.6, y: -12.0))
    p.closeSubpath()

    ctx.setShadow(offset: CGSize(width: 0, height: -2.0), blur: 5.5, color: CGColor(gray: 0, alpha: 0.24))
    ctx.addPath(p)
    ctx.setFillColor(red: 0.06, green: 0.06, blue: 0.07, alpha: 1.0)
    ctx.fillPath()

    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.addPath(p)
    ctx.setStrokeColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.98)
    ctx.setLineWidth(1.4)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.restoreGState()
}

let eventsData = try Data(contentsOf: URL(fileURLWithPath: eventsPath))
let ev = try JSONDecoder().decode(EventsFile.self, from: eventsData)
let total = ev.total
let sx = Double(OUT_W) / ev.w
let sy = Double(OUT_H) / ev.h
let showCursor = !cliNoCursor && (ev.draw_cursor ?? true)
let loopFade = max(0, min(total / 4, cliLoopFade ?? ev.loop_fade ?? 0))
let pointerBase = max(1.6, min(3.4, sx * 0.76))

var pressArr: [Double] = []
pressArr.reserveCapacity(total)
var spPress = Spring1D(x: 0.0)
for i in 0..<total {
    let down = (i < ev.frames.count && ev.frames[i].count >= 3) ? ev.frames[i][2] : 0.0
    spPress.step(target: down, omega: 30.0, dt: 1.0 / 60.0)
    pressArr.append(max(0.0, min(1.0, spPress.x)))
}

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(
    data: nil, width: OUT_W, height: OUT_H, bitsPerComponent: 8,
    bytesPerRow: STRIDE, space: cs,
    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
)!
ctx.interpolationQuality = .high
let fullRect = CGRect(x: 0, y: 0, width: OUT_W, height: OUT_H)

func drawFrame(into c: CGContext, idx i: Int) {
    let p = String(format: "%@/f-%04d.png", framesDir, i)
    guard let img = loadCGImage(p) else {
        fputs("Missing \(p)\n", stderr)
        exit(1)
    }
    c.draw(img, in: fullRect)
    if showCursor && i < ev.frames.count && ev.frames[i].count >= 2 {
        let f = ev.frames[i]
        drawMacPointer(c, atTopLeft: CGPoint(x: CGFloat(f[0] * sx), y: CGFloat(f[1] * sy)), press: pressArr[i], scaleBase: pointerBase)
    }
}

var frame0CG: CGImage? = nil
if loopFade > 0 {
    let ctx0 = CGContext(
        data: nil, width: OUT_W, height: OUT_H, bitsPerComponent: 8,
        bytesPerRow: STRIDE, space: cs,
        bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    )!
    ctx0.interpolationQuality = .high
    drawFrame(into: ctx0, idx: 0)
    frame0CG = ctx0.makeImage()
}

let stdoutFH = FileHandle.standardOutput
let byteCount = OUT_W * OUT_H * 4

for i in 0..<total {
    autoreleasepool {
        drawFrame(into: ctx, idx: i)
        if loopFade > 0, let f0 = frame0CG, i >= total - loopFade {
            let u = smoothstep(Double(i - (total - loopFade) + 1) / Double(loopFade))
            ctx.saveGState()
            ctx.setAlpha(CGFloat(u))
            ctx.draw(f0, in: fullRect)
            ctx.restoreGState()
        }
        if let ptr = ctx.data {
            stdoutFH.write(Data(bytesNoCopy: ptr, count: byteCount, deallocator: .none))
        }
    }
}
