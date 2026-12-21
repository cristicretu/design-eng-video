import Cocoa
import CoreGraphics
import Foundation

// Native Swift CoreGraphics 2K (2560x1440) @ 60fps Real iPhone & Multi-Touch Gesture Compositor.
// Modeled on Benji Taylor / Family mobile product studies:
//   - Machined titanium iPhone 16 Pro hardware frame (continuous corners, Dynamic Island,
//     metallic rim catchlight, side buttons, grounded studio shadow) OR frameless isolated mode
//   - Critically-damped spring camera pan & zoom along the phone (e.g. top-half -> bottom-half)
//   - Multi-touch gesture indicators: tap (press compression + ripple ring), drag/swipe (frosted
//     touch puck with inner dot tracking 1:1), hold (radial progress ring), and pinch (dual pucks)
//
// Usage:
//   swiftc -O composite_mobile.swift -o composite_mobile -framework Cocoa -framework CoreGraphics
//   ./composite_mobile <frames_dir> <events.json> | ffmpeg -y -f rawvideo -pix_fmt bgra -s 2560x1440 -r 60 -i pipe:0 ...

let OUT_W = 2560
let OUT_H = 1440
let STRIDE = OUT_W * 4

struct CamKeyframe: Decodable {
    let frame: Int
    let scale: Double       // 1.0 = full phone; 1.35..1.65 = close-up framing (top/bottom half)
    let pan_y: Double       // vertical offset in output px (+ moves phone UP to show bottom half, - moves DOWN to show top half)
    let pan_x: Double?
    let omega: Double?
}

struct TouchPoint: Decodable {
    let x: Double           // logical screen X (e.g. 0..393)
    let y: Double           // logical screen Y (e.g. 0..852)
    let down: Double        // 0 = lifted/hidden, 1 = touching
    let kind: String?       // "tap" | "drag" | "hold" | "pinch"
    let progress: Double?   // 0..1 optional hold ring fill
    let x2: Double?         // optional 2nd finger X for pinch-to-zoom
    let y2: Double?         // optional 2nd finger Y for pinch-to-zoom
}

struct MobileEvents: Decodable {
    let w: Double           // logical screen width (default 393 for iPhone, 1024 for iPad)
    let h: Double           // logical screen height (default 852 for iPhone, 768 for iPad)
    let total: Int
    let backdrop: String?   // "paper"/"light" (#F5F5F4, default) | "white" (#FFFFFF) | "dark"/"obsidian" | "mesh"
    let device: String?     // "iphone" (default) | "ipad" | "none"
    let touch_style: String? // "frosted" (default) | "minimal_dot" | "ring" | "none"
    let camera_mode: String? // "pan_device" (default) | "fixed"
    let motion_blur: Bool?  // subtle trailing touch glide blur on fast swipes
    let camera_angle: Double? // optional subtle roll angle in degrees
    let dynamic_island: Bool?
    let loop_fade: Int?
    let cam_keyframes: [CamKeyframe]?
    let touches: [TouchPoint]?
}

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: composite_mobile <frames_dir> <events.json>\n", stderr)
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

func drawTouchPuck(_ ctx: CGContext, center pt: CGPoint, alpha: CGFloat, press: CGFloat, kind: String, holdProg: CGFloat, ripple: CGFloat) {
    guard alpha > 0.01 || ripple > 0.01 else { return }
    let cx = pt.x
    let cy = CGFloat(OUT_H) - pt.y

    // Expanding tap release ripple ring
    if ripple > 0.01 && ripple < 0.99 {
        let rR = 34.0 + ripple * 46.0
        let rA = (1.0 - ripple) * 0.42
        ctx.saveGState()
        ctx.setStrokeColor(red: 0.12, green: 0.13, blue: 0.16, alpha: rA)
        ctx.setLineWidth(3.0 * (1.0 - ripple * 0.5))
        ctx.strokeEllipse(in: CGRect(x: cx - rR, y: cy - rR, width: rR * 2, height: rR * 2))
        ctx.restoreGState()
    }

    guard alpha > 0.01 else { return }
    let r: CGFloat = 34.0 * (1.0 - 0.12 * press)

    ctx.saveGState()
    ctx.setAlpha(alpha)

    // Soft grounded shadow under translucent finger puck
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 16, color: CGColor(gray: 0, alpha: 0.24))
    let disc = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
    ctx.setFillColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 0.78)
    ctx.fillEllipse(in: disc)

    // Crisp outer glass ring
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.setStrokeColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.94)
    ctx.setLineWidth(3.2)
    ctx.strokeEllipse(in: disc.insetBy(dx: 1.5, dy: 1.5))

    // Subtle dark hairline outline so puck reads equally cleanly on pure white and dark screens
    ctx.setStrokeColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 0.20)
    ctx.setLineWidth(1.5)
    ctx.strokeEllipse(in: disc)

    // Family / Lochie-style inner contact ring (tightens slightly when dragging/pressing)
    let ir: CGFloat = (kind == "drag" ? 8.5 : 7.0) * (1.0 - 0.12 * press)
    let innerRect = CGRect(x: cx - ir, y: cy - ir, width: ir * 2, height: ir * 2)
    ctx.setStrokeColor(red: 0.12, green: 0.13, blue: 0.16, alpha: 0.42)
    ctx.setLineWidth(3.0)
    ctx.strokeEllipse(in: innerRect)

    // Hold progress arc around outer rim
    if kind == "hold" && holdProg > 0.01 {
        let startA = CGFloat.pi * 0.5
        let endA = startA - holdProg * CGFloat.pi * 2.0
        ctx.beginPath()
        ctx.addArc(center: CGPoint(x: cx, y: cy), radius: r + 5.0, startAngle: startA, endAngle: endA, clockwise: true)
        ctx.setStrokeColor(red: 0.15, green: 0.40, blue: 0.94, alpha: 0.88)
        ctx.setLineWidth(4.0)
        ctx.setLineCap(.round)
        ctx.strokePath()
    }

    ctx.restoreGState()
}

let eventsData = try Data(contentsOf: URL(fileURLWithPath: eventsPath))
let ev = try JSONDecoder().decode(MobileEvents.self, from: eventsData)
let total = ev.total
let bgMode = ev.backdrop ?? "paper"
let devMode = ev.device ?? "iphone"
let showPhone = devMode == "iphone" || devMode == "ipad"
let isIpad = devMode == "ipad"
let showIsland = (ev.dynamic_island ?? true) && !isIpad
let touchStyle = ev.touch_style ?? "frosted"
let camMode = ev.camera_mode ?? "pan_device"
let useMotionBlur = ev.motion_blur ?? true
let baseAngle = ev.camera_angle ?? 0.0
let loopFade = max(0, min(total / 4, ev.loop_fade ?? 0))

// Base device screen geometry at scale = 1.0
let screenH: CGFloat = isIpad ? 1140.0 : 1200.0
let screenW: CGFloat = screenH * CGFloat(ev.w / ev.h)
let bezel: CGFloat = isIpad ? 36.0 : 24.0
let outerW: CGFloat = screenW + bezel * 2
let outerH: CGFloat = screenH + bezel * 2
let screenR: CGFloat = isIpad ? 34.0 : 78.0
let outerR: CGFloat = screenR + bezel * 0.92
let screenX: CGFloat = (CGFloat(OUT_W) - screenW) * 0.5
let screenY: CGFloat = (CGFloat(OUT_H) - screenH) * 0.5
let sx = Double(screenW) / ev.w
let sy = Double(screenH) / ev.h

let kfs = (ev.cam_keyframes ?? [CamKeyframe(frame: 0, scale: 1.0, pan_y: 0, pan_x: 0, omega: 5.5)])
    .sorted { $0.frame < $1.frame }

struct CamState {
    let scale: Double
    let panX: Double
    let panY: Double
}

var camFrames: [CamState] = []
camFrames.reserveCapacity(total)
var spScale = Spring1D(x: kfs.first?.scale ?? 1.0)
var spPanX = Spring1D(x: kfs.first?.pan_x ?? 0.0)
var spPanY = Spring1D(x: kfs.first?.pan_y ?? 0.0)

var kfIdx = 0
for i in 0..<total {
    while kfIdx + 1 < kfs.count && kfs[kfIdx + 1].frame <= i { kfIdx += 1 }
    let kf = kfs[kfIdx]
    let om = kf.omega ?? 5.6
    spScale.step(target: kf.scale, omega: om, dt: 1.0 / 60.0)
    spPanX.step(target: kf.pan_x ?? 0.0, omega: om, dt: 1.0 / 60.0)
    spPanY.step(target: kf.pan_y, omega: om, dt: 1.0 / 60.0)
    camFrames.append(CamState(scale: spScale.x, panX: spPanX.x, panY: spPanY.x))
}

// Smooth touch alpha, press, and tap-release ripples
var touchAlpha: [Double] = Array(repeating: 0, count: total)
var touchPress: [Double] = Array(repeating: 0, count: total)
var tapRipple: [Double] = Array(repeating: 0, count: total)
if let touches = ev.touches, touches.count >= total {
    var spA = Spring1D(x: touches[0].down > 0.5 ? 1.0 : 0.0)
    var spP = Spring1D(x: touches[0].down > 0.5 ? 1.0 : 0.0)
    var lastTapUp = -999
    for i in 0..<total {
        let d = touches[i].down > 0.5 ? 1.0 : 0.0
        if i > 0 && touches[i - 1].down > 0.5 && d < 0.5 && (touches[i - 1].kind ?? "tap") == "tap" {
            lastTapUp = i
        }
        spA.step(target: d, omega: d > 0.5 ? 24.0 : 18.0, dt: 1.0 / 60.0)
        spP.step(target: d, omega: 28.0, dt: 1.0 / 60.0)
        touchAlpha[i] = max(0.0, min(1.0, spA.x))
        touchPress[i] = max(0.0, min(1.0, spP.x))
        let dtUp = i - lastTapUp
        if dtUp >= 0 && dtUp < 20 {
            tapRipple[i] = Double(dtUp) / 20.0
        }
    }
}

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(
    data: nil, width: OUT_W, height: OUT_H, bitsPerComponent: 8,
    bytesPerRow: STRIDE, space: cs,
    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
)!
ctx.interpolationQuality = .high

let fullRect = CGRect(x: 0, y: 0, width: OUT_W, height: OUT_H)
let screenRectCG = CGRect(x: screenX, y: CGFloat(OUT_H) - screenY - screenH, width: screenW, height: screenH)
let outerRectCG = screenRectCG.insetBy(dx: -bezel, dy: -bezel)
let screenPath = CGPath(roundedRect: screenRectCG, cornerWidth: screenR, cornerHeight: screenR, transform: nil)
let outerPath = CGPath(roundedRect: outerRectCG, cornerWidth: outerR, cornerHeight: outerR, transform: nil)

func drawBackdrop(_ c: CGContext) {
    if bgMode == "white" {
        c.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        c.fill(fullRect)
    } else if bgMode == "dark" {
        c.setFillColor(red: 0.045, green: 0.048, blue: 0.060, alpha: 1.0)
        c.fill(fullRect)
    } else {
        // Warm Benji/Family gallery studio surface (#F5F5F4)
        c.setFillColor(red: 0.961, green: 0.961, blue: 0.957, alpha: 1.0)
        c.fill(fullRect)
    }
}

func drawPhoneHardware(_ c: CGContext, appImg: CGImage) {
    // 1. Machined titanium side buttons (volume + action on left, power on right)
    let btnCol = CGColor(colorSpace: cs, components: [0.22, 0.22, 0.24, 1.0])!
    c.setFillColor(btnCol)
    let btnW: CGFloat = 5.5
    // Left side: Action + Vol Up + Vol Down
    c.fill(CGRect(x: outerRectCG.minX - btnW, y: outerRectCG.maxY - 260, width: btnW + 2, height: 48))
    c.fill(CGRect(x: outerRectCG.minX - btnW, y: outerRectCG.maxY - 390, width: btnW + 2, height: 96))
    c.fill(CGRect(x: outerRectCG.minX - btnW, y: outerRectCG.maxY - 510, width: btnW + 2, height: 96))
    // Right side: Power button
    c.fill(CGRect(x: outerRectCG.maxX - 2, y: outerRectCG.maxY - 450, width: btnW + 2, height: 140))

    // 2. Soft grounded studio shadow + obsidian titanium body
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -26), blur: 78, color: CGColor(gray: 0, alpha: bgMode == "dark" ? 0.65 : 0.18))
    c.addPath(outerPath)
    c.setFillColor(red: 0.055, green: 0.056, blue: 0.062, alpha: 1.0)
    c.fillPath()
    c.restoreGState()

    // 3. Brushed titanium outer metallic rim
    c.saveGState()
    c.addPath(outerPath)
    c.setStrokeColor(red: 0.42, green: 0.43, blue: 0.46, alpha: 0.85)
    c.setLineWidth(4.5)
    c.strokePath()

    let innerRim = CGPath(roundedRect: outerRectCG.insetBy(dx: 4.5, dy: 4.5), cornerWidth: outerR - 4, cornerHeight: outerR - 4, transform: nil)
    c.addPath(innerRim)
    c.setStrokeColor(red: 0.14, green: 0.15, blue: 0.17, alpha: 0.95)
    c.setLineWidth(3.0)
    c.strokePath()
    c.restoreGState()

    // 4. Clipped Retina iOS display
    c.saveGState()
    c.addPath(screenPath)
    c.clip()
    c.draw(appImg, in: screenRectCG)

    // 5. Real Dynamic Island capsule (exact iPhone 16 Pro proportions)
    if showIsland {
        let diW: CGFloat = screenW * 0.315
        let diH: CGFloat = 48.0
        let diX: CGFloat = screenRectCG.midX - diW * 0.5
        let diY: CGFloat = screenRectCG.maxY - 20.0 - diH
        let diRect = CGRect(x: diX, y: diY, width: diW, height: diH)
        let diPath = CGPath(roundedRect: diRect, cornerWidth: diH * 0.5, cornerHeight: diH * 0.5, transform: nil)
        c.addPath(diPath)
        c.setFillColor(red: 0.02, green: 0.02, blue: 0.025, alpha: 1.0)
        c.fillPath()
        // Subtle front camera lens reflection
        let camR: CGFloat = 8.0
        let camRect = CGRect(x: diRect.maxX - 28.0 - camR, y: diRect.midY - camR, width: camR * 2, height: camR * 2)
        c.setFillColor(red: 0.08, green: 0.10, blue: 0.18, alpha: 0.95)
        c.fillEllipse(in: camRect)
    }
    c.restoreGState()

    // Subtle glass screen edge catchlight
    c.saveGState()
    c.addPath(screenPath)
    c.setStrokeColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.08)
    c.setLineWidth(1.5)
    c.strokePath()
    c.restoreGState()
}

func drawFrame(into c: CGContext, idx i: Int) {
    let p = String(format: "%@/f-%04d.png", framesDir, i)
    guard let appImg = loadCGImage(p) else {
        fputs("Missing \(p)\n", stderr)
        exit(1)
    }
    drawBackdrop(c)

    let cam = camFrames[i]
    let sc = camMode == "fixed" ? CGFloat(1.0) : CGFloat(cam.scale)
    let pxOff = camMode == "fixed" ? CGFloat(0.0) : CGFloat(cam.panX)
    let pyOff = camMode == "fixed" ? CGFloat(0.0) : CGFloat(cam.panY)
    c.saveGState()
    c.translateBy(x: CGFloat(OUT_W) * 0.5 + pxOff, y: CGFloat(OUT_H) * 0.5 + pyOff)
    if abs(baseAngle) > 0.001 { c.rotate(by: CGFloat(baseAngle * .pi / 180.0)) }
    c.scaleBy(x: sc, y: sc)
    c.translateBy(x: -CGFloat(OUT_W) * 0.5, y: -CGFloat(OUT_H) * 0.5)

    if showPhone {
        drawPhoneHardware(c, appImg: appImg)
    } else {
        c.draw(appImg, in: fullRect)
    }

    // Draw touch puck(s) inside device coordinate space so they track 1:1 with the screen!
    if touchStyle != "none", let touches = ev.touches, i < touches.count {
        let tp = touches[i]
        let kind = tp.kind ?? "tap"
        let baseX = showPhone ? screenX : 0
        let baseY = showPhone ? screenY : 0
        let scaleX = showPhone ? sx : (Double(OUT_W) / ev.w)
        let scaleY = showPhone ? sy : (Double(OUT_H) / ev.h)
        let pt1 = CGPoint(x: baseX + CGFloat(tp.x * scaleX), y: baseY + CGFloat(tp.y * scaleY))
        if useMotionBlur && i > 0 && touches[i - 1].down > 0.5 && tp.down > 0.5 {
            let prev = touches[i - 1]
            let dx = CGFloat((tp.x - prev.x) * scaleX)
            let dy = CGFloat((tp.y - prev.y) * scaleY)
            if hypot(dx, dy) > 8.0 {
                let trail = CGPoint(x: pt1.x - dx * 0.45, y: pt1.y - dy * 0.45)
                drawTouchPuck(c, center: trail, alpha: CGFloat(touchAlpha[i] * 0.28), press: CGFloat(touchPress[i]),
                              kind: kind, holdProg: 0, ripple: 0)
            }
        }
        drawTouchPuck(c, center: pt1, alpha: CGFloat(touchAlpha[i]), press: CGFloat(touchPress[i]),
                      kind: kind, holdProg: CGFloat(tp.progress ?? 0), ripple: CGFloat(tapRipple[i]))
        if let x2 = tp.x2, let y2 = tp.y2 {
            let pt2 = CGPoint(x: baseX + CGFloat(x2 * scaleX), y: baseY + CGFloat(y2 * scaleY))
            drawTouchPuck(c, center: pt2, alpha: CGFloat(touchAlpha[i]), press: CGFloat(touchPress[i]),
                          kind: kind, holdProg: 0, ripple: 0)
        }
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
