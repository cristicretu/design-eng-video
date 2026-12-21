import Cocoa
import CoreGraphics
import Foundation

// Native Swift CoreGraphics 2K (2560x1440) @ 60fps Screen Studio-style Spring Zoom Compositor.
// Streams raw BGRA frames directly to stdout for zero-overhead piping into ffmpeg.
//
// Usage:
//   swiftc -O composite_zoom.swift -o composite_zoom -framework Cocoa -framework CoreGraphics
//   ./composite_zoom <frames_dir> <events.json> | ffmpeg -y -f rawvideo -pix_fmt bgra -s 2560x1440 -r 60 -i pipe:0 ...

let OUT_W = 2560
let OUT_H = 1440
let STRIDE = OUT_W * 4

struct ZoomKeyframe: Decodable {
    let frame: Int
    let scale: Double
    let fx: Double
    let fy: Double
    let omega: Double?
}

struct EventsFile: Decodable {
    let w: Double
    let h: Double
    let total: Int
    let backdrop: String?         // "dark" (default) | "light"
    let traffic_lights: Bool?     // draw exact macOS traffic lights (cy=26pt, x=25/45/65pt)
    let draw_cursor: Bool?        // overlay crisp vector macOS pointer with shutter motion blur
    let loop_fade: Int?           // 0 = exact cyclical loop; 14..18 = subtle crossfade tail
    let zoom_keyframes: [ZoomKeyframe]?
    let frames: [[Double]]        // [x, y, down]
}

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: composite_zoom <frames_dir> <events.json>\n", stderr)
    exit(2)
}

var framesDir = CommandLine.arguments[1]
while framesDir.count > 1 && framesDir.hasSuffix("/") { framesDir.removeLast() }
let eventsPath = CommandLine.arguments[2]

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

func renderBackdrop(dark: Bool) -> CGImage {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil, width: OUT_W, height: OUT_H, bitsPerComponent: 8,
        bytesPerRow: STRIDE, space: cs,
        bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    )!

    if dark {
        let baseCols = [
            CGColor(colorSpace: cs, components: [0.036, 0.041, 0.056, 1.0])!,
            CGColor(colorSpace: cs, components: [0.054, 0.061, 0.084, 1.0])!,
            CGColor(colorSpace: cs, components: [0.026, 0.029, 0.042, 1.0])!,
        ] as CFArray
        let grad = CGGradient(colorsSpace: cs, colors: baseCols, locations: [0.0, 0.52, 1.0])!
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(OUT_H)), end: CGPoint(x: 0, y: 0), options: [])

        // startRadius MUST be 0 + drawsBeforeStartLocation to prevent center pinhole artifacts!
        let orb1 = CGGradient(colorsSpace: cs, colors: [
            CGColor(colorSpace: cs, components: [0.16, 0.21, 0.34, 0.22])!,
            CGColor(colorSpace: cs, components: [0.10, 0.13, 0.22, 0.08])!,
            CGColor(colorSpace: cs, components: [0.04, 0.05, 0.08, 0.0])!,
        ] as CFArray, locations: [0.0, 0.48, 1.0])!
        ctx.drawRadialGradient(orb1, startCenter: CGPoint(x: 720, y: 1120), startRadius: 0,
                               endCenter: CGPoint(x: 720, y: 1120), endRadius: 960, options: [.drawsBeforeStartLocation])

        let orb2 = CGGradient(colorsSpace: cs, colors: [
            CGColor(colorSpace: cs, components: [0.22, 0.17, 0.28, 0.14])!,
            CGColor(colorSpace: cs, components: [0.12, 0.10, 0.17, 0.05])!,
            CGColor(colorSpace: cs, components: [0.04, 0.04, 0.06, 0.0])!,
        ] as CFArray, locations: [0.0, 0.50, 1.0])!
        ctx.drawRadialGradient(orb2, startCenter: CGPoint(x: 1960, y: 340), startRadius: 0,
                               endCenter: CGPoint(x: 1960, y: 340), endRadius: 880, options: [.drawsBeforeStartLocation])
    } else {
        let baseCols = [
            CGColor(colorSpace: cs, components: [0.955, 0.960, 0.968, 1.0])!,
            CGColor(colorSpace: cs, components: [0.925, 0.932, 0.944, 1.0])!,
        ] as CFArray
        let grad = CGGradient(colorsSpace: cs, colors: baseCols, locations: [0.0, 1.0])!
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(OUT_H)), end: CGPoint(x: 0, y: 0), options: [])
    }

    // 1-LSB LCG dither to eliminate 8-bit H.264 gradient banding
    if let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self) {
        var state: UInt32 = 0x5EED1440
        for i in 0..<(OUT_W * OUT_H) {
            state = state &* 1664525 &+ 1013904223
            let d = Int((state >> 24) & 3) - 1
            let off = i * 4
            for c in 0..<3 {
                let v = Int(ptr[off + c]) + (d > 1 ? 0 : d)
                ptr[off + c] = UInt8(max(0, min(255, v)))
            }
        }
    }
    return ctx.makeImage()!
}

func drawArrowOnce(_ ctx: CGContext, atTopLeft pt: CGPoint, scale s: CGFloat, alpha: CGFloat, withShadow: Bool) {
    let cx = pt.x
    let cy = CGFloat(OUT_H) - pt.y
    ctx.saveGState()
    ctx.setAlpha(alpha)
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

    if withShadow {
        ctx.setShadow(offset: CGSize(width: 0, height: -2.2), blur: 5.5, color: CGColor(gray: 0, alpha: 0.50))
    }
    ctx.addPath(p)
    ctx.setFillColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1.0)
    ctx.fillPath()

    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.addPath(p)
    ctx.setStrokeColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.96)
    ctx.setLineWidth(1.35)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.restoreGState()
}

func drawMacPointer(_ ctx: CGContext, atTopLeft pt: CGPoint, vel: CGPoint, pressAmount: Double) {
    let s = CGFloat(1.74 - 0.18 * pressAmount)
    let speed = hypot(vel.x, vel.y)
    if speed > 9.0 {
        let blurFrac: CGFloat = min(0.55, speed / 48.0) * 0.45
        for k in 1...3 {
            let frac = CGFloat(k) / 3.0 * blurFrac
            let trailPt = CGPoint(x: pt.x - vel.x * frac, y: pt.y - vel.y * frac)
            drawArrowOnce(ctx, atTopLeft: trailPt, scale: s, alpha: 0.15 * (1.0 - CGFloat(k - 1) * 0.28), withShadow: false)
        }
    }
    drawArrowOnce(ctx, atTopLeft: pt, scale: s, alpha: 1.0, withShadow: true)
}

let eventsData = try Data(contentsOf: URL(fileURLWithPath: eventsPath))
let ev = try JSONDecoder().decode(EventsFile.self, from: eventsData)
let total = ev.total
let isDark = (ev.backdrop ?? "dark") != "light"
let showTL = ev.traffic_lights ?? false
let showCursor = ev.draw_cursor ?? true
let loopFade = max(0, min(total / 4, ev.loop_fade ?? 0))

// Fit captured window neatly inside 2560x1440 with generous studio breathing room
let maxWinW: CGFloat = 2120
let maxWinH: CGFloat = 1280
let aspect = CGFloat(ev.w / ev.h)
let winW: CGFloat = (maxWinW / maxWinH > aspect) ? (maxWinH * aspect) : maxWinW
let winH: CGFloat = winW / aspect
let winX: CGFloat = (CGFloat(OUT_W) - winW) * 0.5
let winY: CGFloat = (CGFloat(OUT_H) - winH) * 0.5
let winR: CGFloat = 24
let winScaleX = Double(winW) / ev.w
let winScaleY = Double(winH) / ev.h

let keyframes = (ev.zoom_keyframes ?? [ZoomKeyframe(frame: 0, scale: 1.0, fx: 1280, fy: 720, omega: 6.0)])
    .sorted { $0.frame < $1.frame }

struct CamState {
    let scale: Double
    let fx: Double
    let fy: Double
    let press: Double
}

var camFrames: [CamState] = []
camFrames.reserveCapacity(total)
var spScale = Spring1D(x: keyframes.first?.scale ?? 1.0)
var spFx = Spring1D(x: keyframes.first?.fx ?? 1280.0)
var spFy = Spring1D(x: keyframes.first?.fy ?? 720.0)
var spPress = Spring1D(x: 0.0)

var kfIdx = 0
for i in 0..<total {
    while kfIdx + 1 < keyframes.count && keyframes[kfIdx + 1].frame <= i {
        kfIdx += 1
    }
    let kf = keyframes[kfIdx]
    let omega = kf.omega ?? 5.8
    let down = (i < ev.frames.count && ev.frames[i].count >= 3 && ev.frames[i][2] > 0.5) ? 1.0 : 0.0

    spScale.step(target: kf.scale, omega: omega, dt: 1.0 / 60.0)
    spFx.step(target: kf.fx, omega: omega * 0.92, dt: 1.0 / 60.0)
    spFy.step(target: kf.fy, omega: omega * 0.92, dt: 1.0 / 60.0)
    spPress.step(target: down, omega: 28.0, dt: 1.0 / 60.0)

    var sc = max(1.0, spScale.x)
    var fxRaw = spFx.x
    var fyRaw = spFy.x
    if loopFade > 0 && i >= total - loopFade - 14 {
        let lu = smoothstep(Double(i - (total - loopFade - 14)) / 13.0)
        sc = sc * (1.0 - lu) + (keyframes.first?.scale ?? 1.0) * lu
        fxRaw = fxRaw * (1.0 - lu) + (keyframes.first?.fx ?? 1280.0) * lu
        fyRaw = fyRaw * (1.0 - lu) + (keyframes.first?.fy ?? 720.0) * lu
    }

    let halfW = Double(OUT_W) / (2.0 * sc)
    let halfH = Double(OUT_H) / (2.0 * sc)
    let cFx = max(halfW, min(Double(OUT_W) - halfW, fxRaw))
    let cFy = max(halfH, min(Double(OUT_H) - halfH, fyRaw))
    camFrames.append(CamState(scale: sc, fx: cFx, fy: cFy, press: max(0.0, min(1.0, spPress.x))))
}

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let wallImg = renderBackdrop(dark: isDark)

let ctx = CGContext(
    data: nil, width: OUT_W, height: OUT_H, bitsPerComponent: 8,
    bytesPerRow: STRIDE, space: cs,
    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
)!
ctx.interpolationQuality = .high

let winRectCG = CGRect(x: winX, y: CGFloat(OUT_H) - winY - winH, width: winW, height: winH)
let winPath = CGPath(roundedRect: winRectCG, cornerWidth: winR, cornerHeight: winR, transform: nil)

func drawFrame(into c: CGContext, frameIdx i: Int, appImg: CGImage) {
    let cam = camFrames[i]
    let sc = CGFloat(cam.scale)
    let fxCG = CGFloat(cam.fx)
    let fyCG = CGFloat(OUT_H) - CGFloat(cam.fy)

    c.saveGState()
    c.translateBy(x: CGFloat(OUT_W) * 0.5, y: CGFloat(OUT_H) * 0.5)
    c.scaleBy(x: sc, y: sc)
    c.translateBy(x: -fxCG, y: -fyCG)

    c.draw(wallImg, in: CGRect(x: 0, y: 0, width: OUT_W, height: OUT_H))

    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -34), blur: 84, color: CGColor(gray: 0, alpha: isDark ? 0.68 : 0.24))
    c.addPath(winPath)
    c.setFillColor(red: isDark ? 0.08 : 1.0, green: isDark ? 0.085 : 1.0, blue: isDark ? 0.10 : 1.0, alpha: 1.0)
    c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(winPath)
    c.clip()
    c.draw(appImg, in: winRectCG)
    c.restoreGState()

    c.saveGState()
    c.addPath(winPath)
    c.setStrokeColor(red: isDark ? 1.0 : 0.0, green: isDark ? 1.0 : 0.0, blue: isDark ? 1.0 : 0.0, alpha: isDark ? 0.11 : 0.09)
    c.setLineWidth(1.5 / sc)
    c.strokePath()
    c.restoreGState()

    if showTL {
        let tlCyWorld = winY + 26.0 * CGFloat(winScaleY)
        let tlYCG = CGFloat(OUT_H) - tlCyWorld
        let tlR: CGFloat = 6.0 * CGFloat(winScaleX)
        let tlCols: [(CGFloat, CGFloat, CGFloat)] = [
            (0.992, 0.373, 0.337),
            (0.996, 0.741, 0.180),
            (0.153, 0.788, 0.247),
        ]
        for (k, col) in tlCols.enumerated() {
            let tx = winX + (25.0 + CGFloat(k) * 20.0) * CGFloat(winScaleX)
            let rRect = CGRect(x: tx - tlR, y: tlYCG - tlR, width: tlR * 2, height: tlR * 2)
            c.setFillColor(red: col.0, green: col.1, blue: col.2, alpha: 0.96)
            c.fillEllipse(in: rRect)
            c.setStrokeColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.22)
            c.setLineWidth(1.0)
            c.strokeEllipse(in: rRect.insetBy(dx: 0.5, dy: 0.5))
        }
    }

    if showCursor && i < ev.frames.count && ev.frames[i].count >= 2 {
        let f = ev.frames[i]
        let px = winX + CGFloat(f[0] * winScaleX)
        let py = winY + CGFloat(f[1] * winScaleY)
        var vel = CGPoint.zero
        if i > 0 && i - 1 < ev.frames.count {
            let fp = ev.frames[i - 1]
            vel = CGPoint(x: CGFloat((f[0] - fp[0]) * winScaleX), y: CGFloat((f[1] - fp[1]) * winScaleY))
        }
        drawMacPointer(c, atTopLeft: CGPoint(x: px, y: py), vel: vel, pressAmount: cam.press)
    }

    c.restoreGState()
}

var frame0CG: CGImage? = nil
if loopFade > 0 {
    let ctx0 = CGContext(
        data: nil, width: OUT_W, height: OUT_H, bitsPerComponent: 8,
        bytesPerRow: STRIDE, space: cs,
        bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    )!
    ctx0.interpolationQuality = .high
    if let img0 = loadCGImage("\(framesDir)/f-0000.png") {
        drawFrame(into: ctx0, frameIdx: 0, appImg: img0)
        frame0CG = ctx0.makeImage()
    }
}

let stdoutFH = FileHandle.standardOutput
let byteCount = OUT_W * OUT_H * 4
let fullRect = CGRect(x: 0, y: 0, width: OUT_W, height: OUT_H)

for i in 0..<total {
    autoreleasepool {
        let p = String(format: "%@/f-%04d.png", framesDir, i)
        guard let appImg = loadCGImage(p) else {
            fputs("Missing frame \(p)\n", stderr)
            exit(1)
        }
        drawFrame(into: ctx, frameIdx: i, appImg: appImg)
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
