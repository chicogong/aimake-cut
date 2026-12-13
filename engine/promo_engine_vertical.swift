import Foundation
import CoreGraphics
import CoreText
import ImageIO
import AppKit

// Native 9:16 Vertical Designer Engine (1080x1920 @ 30fps, BT.709)
// Enforces universal TikTok / Xiaohongshu / WeChat Channels / Reels / Shorts UI Safe Zones:
//   Top clear: 0..210 | Bottom clear: 1470..1920 | Golden stage: y 210..1350 | Subtitle band: y 1378..1448
// Usage: promo_engine_vertical <storyboard.json> <subtitles.json> <bgm.wav> <out.mp4>

let W = 1080
let H = 1920
let FPS = 30

struct BentoTile: Decodable {
    let tag: String?
    let big: String?
    let title: String
    let desc: String
}

struct CameraKeyframe: Decodable {
    let t: Double
    let scale: Double
    let focus: [Double]
    let ease: String?
}

struct CursorKeyframe: Decodable {
    let t: Double
    let pos: [Double]
    let click: Bool?
    let hide: Bool?
}

struct AnnotationSpec: Decodable {
    let type: String          // spotlight | circle | box | arrow | callout
    let start: Double
    let end: Double
    let rect: [Double]?
    let from: [Double]?
    let to: [Double]?
    let anchor: [Double]?
    let text: String?
    let side: String?
    let color: String?
    let dim: Double?
}

struct VScene: Decodable {
    let start: Double
    let end: Double
    let kind: String          // v_editorial_hook | v_hero_object | v_bento_grid | v_diagram_pan | v_cta_poster
    let dark: Bool?
    let index_label: String?  // e.g. "01 / PAIN", "FIG.02"
    let headline: String?
    let headline2: String?
    let subtitle: String?
    let image: String?
    let bullets: [String]?
    let tiles: [BentoTile]?
    let url: String?
    let footer: String?
    let transition: String?
    let camera: [CameraKeyframe]?
    let cursor: [CursorKeyframe]?
    let annotations: [AnnotationSpec]?
}

struct VStoryboard: Decodable {
    let product: String
    let brand_wordmark: String
    let theme: String         // swiss_editorial | apple_bento | linear_noir
    let duration_sec: Double
    let scenes: [VScene]
}

struct SubCue: Decodable { let id: Int; let start: Double; let end: Double; let text: String }
struct SubFile: Decodable { let cues: [SubCue] }

func clamp01(_ x: Double) -> Double { max(0.0, min(1.0, x)) }
func easeOutCubic(_ t: Double) -> Double { let u = 1.0 - clamp01(t); return 1.0 - u * u * u }
func easeSpring(_ t: Double, stiffness: Double = 190.0, damping: Double = 21.0) -> Double {
    let x = max(0.0, t)
    if x <= 0.0 { return 0.0 }
    if x >= 1.5 { return 1.0 }
    let w0 = sqrt(stiffness)
    let zeta = damping / (2.0 * w0)
    if zeta < 1.0 {
        let wd = w0 * sqrt(1.0 - zeta * zeta)
        let decay = exp(-zeta * w0 * x)
        let val = 1.0 - decay * (cos(wd * x) + (zeta * w0 / wd) * sin(wd * x))
        return max(0.0, min(1.06, val))
    }
    return clamp01(1.0 - exp(-w0 * x) * (1.0 + w0 * x))
}
func easeInOutCubic(_ t: Double) -> Double { let x = clamp01(t); return x < 0.5 ? 4*x*x*x : 1 - pow(-2*x+2, 3)/2 }
func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = clamp01((x - a) / max(1e-6, b - a)); return t*t*(3 - 2*t) }

struct RGB {
    let r: CGFloat, g: CGFloat, b: CGFloat
    func color(_ a: CGFloat = 1.0) -> CGColor { CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])! }
    func ns(_ a: CGFloat = 1.0) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
}

struct VTheme {
    let bgLight: RGB; let bgDark: RGB; let cardLight: RGB; let cardDark: RGB
    let ink: RGB; let muted: RGB; let accent: RGB; let accentSoft: RGB; let warn: RGB
    let hairlineLight: RGB; let hairlineDark: RGB
}

func resolveVTheme(_ name: String) -> VTheme {
    switch name {
    case "apple_bento", "apple_light":
        return VTheme(
            bgLight: RGB(r: 0.961, g: 0.969, b: 0.980), bgDark: RGB(r: 0.067, g: 0.086, b: 0.129),
            cardLight: RGB(r: 1, g: 1, b: 1), cardDark: RGB(r: 0.106, g: 0.137, b: 0.200),
            ink: RGB(r: 0.075, g: 0.098, b: 0.145), muted: RGB(r: 0.40, g: 0.44, b: 0.51),
            accent: RGB(r: 0.0, g: 0.443, b: 0.890), accentSoft: RGB(r: 0.42, g: 0.72, b: 0.98),
            warn: RGB(r: 0.922, g: 0.345, b: 0.286),
            hairlineLight: RGB(r: 0.85, g: 0.88, b: 0.92), hairlineDark: RGB(r: 0.22, g: 0.27, b: 0.35)
        )
    case "linear_noir", "studio_dark":
        return VTheme(
            bgLight: RGB(r: 0.043, g: 0.055, b: 0.082), bgDark: RGB(r: 0.035, g: 0.043, b: 0.067),
            cardLight: RGB(r: 0.086, g: 0.106, b: 0.153), cardDark: RGB(r: 0.078, g: 0.098, b: 0.141),
            ink: RGB(r: 0.96, g: 0.97, b: 0.99), muted: RGB(r: 0.58, g: 0.64, b: 0.74),
            accent: RGB(r: 0.133, g: 0.773, b: 0.576), accentSoft: RGB(r: 0.36, g: 0.88, b: 0.76),
            warn: RGB(r: 0.961, g: 0.545, b: 0.251),
            hairlineLight: RGB(r: 0.18, g: 0.22, b: 0.30), hairlineDark: RGB(r: 0.16, g: 0.20, b: 0.28)
        )
    default: // swiss_editorial
        return VTheme(
            bgLight: RGB(r: 0.976, g: 0.973, b: 0.953), bgDark: RGB(r: 0.078, g: 0.208, b: 0.169),
            cardLight: RGB(r: 1.0, g: 1.0, b: 1.0), cardDark: RGB(r: 0.055, g: 0.157, b: 0.125),
            ink: RGB(r: 0.105, g: 0.155, b: 0.150), muted: RGB(r: 0.35, g: 0.42, b: 0.40),
            accent: RGB(r: 0.878, g: 0.427, b: 0.294), accentSoft: RGB(r: 0.56, g: 0.77, b: 0.66),
            warn: RGB(r: 0.878, g: 0.427, b: 0.294),
            hairlineLight: RGB(r: 0.83, g: 0.85, b: 0.82), hairlineDark: RGB(r: 0.20, g: 0.36, b: 0.30)
        )
    }
}

func cgRect(_ x: CGFloat, _ yTop: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: CGFloat(H) - yTop - h, width: w, height: h) }
func fillRect(_ ctx: CGContext, _ x: CGFloat, _ yTop: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CGColor) { ctx.setFillColor(c); ctx.fill(cgRect(x, yTop, w, h)) }
func drawRoundedRect(_ ctx: CGContext, _ x: CGFloat, _ yTop: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat, fill: CGColor?, stroke: CGColor? = nil, lw: CGFloat = 1.2, shA: CGFloat = 0, shB: CGFloat = 28, shY: CGFloat = -12) {
    let path = CGPath(roundedRect: cgRect(x, yTop, w, h), cornerWidth: r, cornerHeight: r, transform: nil)
    ctx.saveGState()
    if shA > 0 { ctx.setShadow(offset: CGSize(width: 0, height: shY), blur: shB, color: CGColor(gray: 0.02, alpha: shA)) }
    if let f = fill { ctx.addPath(path); ctx.setFillColor(f); ctx.fillPath() }
    ctx.restoreGState()
    if let s = stroke { ctx.saveGState(); ctx.addPath(path); ctx.setStrokeColor(s); ctx.setLineWidth(lw); ctx.strokePath(); ctx.restoreGState() }
}
func makeFont(_ name: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont { NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: weight) }
func measureW(_ text: String, font: NSFont) -> CGFloat {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    return ceil(CTLineGetBoundsWithOptions(line, .useOpticalBounds).width)
}
func drawText(_ ctx: CGContext, _ text: String, x: CGFloat, yTop: CGFloat, font: NSFont, color: NSColor, align: String = "left", alpha: CGFloat = 1.0) {
    guard alpha > 0.005 else { return }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color.withAlphaComponent(color.alphaComponent * alpha)]))
    var asc: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
    let w = CGFloat(CTLineGetTypographicBounds(line, &asc, &d, &l))
    let dx = align == "center" ? x - w / 2 : (align == "right" ? x - w : x)
    ctx.saveGState(); ctx.textMatrix = .identity; ctx.textPosition = CGPoint(x: dx, y: CGFloat(H) - yTop - asc); CTLineDraw(line, ctx); ctx.restoreGState()
}
func drawAmbientGlow(_ ctx: CGContext, cx: CGFloat, cyTop: CGFloat, radius: CGFloat, rgb: RGB, alpha: CGFloat) {
    let colors = [rgb.color(alpha), rgb.color(0.0)] as CFArray
    guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) else { return }
    let pt = CGPoint(x: cx, y: CGFloat(H) - cyTop)
    ctx.saveGState()
    ctx.drawRadialGradient(grad, startCenter: pt, startRadius: 0, endCenter: pt, endRadius: radius, options: [])
    ctx.restoreGState()
}

var imgCache: [String: CGImage] = [:]
func loadImg(_ path: String) -> CGImage {
    if let c = imgCache[path] { return c }
    let p = (path as NSString).expandingTildeInPath
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { fatalError("Missing image: \(p)") }
    imgCache[path] = img; return img
}
func drawImgFit(_ ctx: CGContext, _ img: CGImage, x: CGFloat, yTop: CGFloat, w: CGFloat, h: CGFloat, zoom: CGFloat = 1.0, panX: CGFloat = 0, radius: CGFloat = 16, alpha: CGFloat = 1.0) {
    let iw = CGFloat(img.width), ih = CGFloat(img.height)
    let sc = min(w / iw, h / ih) * zoom
    let dw = iw * sc, dh = ih * sc
    let dx = x + (w - dw) / 2 + panX, dy = yTop + (h - dh) / 2
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: cgRect(x, yTop, w, h), cornerWidth: radius, cornerHeight: radius, transform: nil)); ctx.clip()
    ctx.setAlpha(alpha); ctx.interpolationQuality = .high
    ctx.draw(img, in: cgRect(dx, dy, dw, dh))
    ctx.restoreGState()
}
func drawImgCoverPan(_ ctx: CGContext, _ img: CGImage, x: CGFloat, yTop: CGFloat, w: CGFloat, h: CGFloat, panProg: Double, radius: CGFloat = 20, alpha: CGFloat = 1.0) {
    // For wide 4K diagrams in 9:16: scale by height so text is HUGE & crisp, pan smoothly left -> right!
    let iw = CGFloat(img.width), ih = CGFloat(img.height)
    let sc = (h / ih) * 0.96
    let dw = iw * sc, dh = ih * sc
    let overflow = max(0, dw - w + 40)
    let dx = overflow > 0 ? (x + 20 - overflow * CGFloat(clamp01(panProg))) : (x + (w - dw) / 2)
    let dy = yTop + (h - dh) / 2
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: cgRect(x, yTop, w, h), cornerWidth: radius, cornerHeight: radius, transform: nil)); ctx.clip()
    ctx.setAlpha(alpha); ctx.interpolationQuality = .high
    ctx.draw(img, in: cgRect(dx, dy, dw, dh))
    ctx.restoreGState()
}

// MARK: - Vertical Director Motion Primitives
func cgPt(_ x: CGFloat, _ yTop: CGFloat) -> CGPoint { CGPoint(x: x, y: CGFloat(H) - yTop) }

func resolveVColor(_ name: String?, defaultRGB: RGB, theme: VTheme) -> RGB {
    switch name ?? "" {
    case "accent": return theme.accent
    case "warn":   return theme.warn
    case "soft":   return theme.accentSoft
    case "white":  return cIvoryW
    default:       return defaultRGB
    }
}

struct VViewport {
    let frameX: CGFloat, frameY: CGFloat, frameW: CGFloat, frameH: CGFloat
    let imgX: CGFloat, imgY: CGFloat, imgW: CGFloat, imgH: CGFloat
    func pt(_ nx: Double, _ ny: Double) -> (CGFloat, CGFloat) { (imgX + CGFloat(nx) * imgW, imgY + CGFloat(ny) * imgH) }
    func rect(_ r: [Double]) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
        guard r.count >= 4 else { return (imgX, imgY, 0, 0) }
        return (imgX + CGFloat(r[0]) * imgW, imgY + CGFloat(r[1]) * imgH, CGFloat(r[2]) * imgW, CGFloat(r[3]) * imgH)
    }
}

func sampleVCamera(_ keyframes: [CameraKeyframe], lt: Double) -> (scale: Double, fx: Double, fy: Double) {
    guard !keyframes.isEmpty else { return (1.0, 0.5, 0.5) }
    if lt <= keyframes[0].t || keyframes.count == 1 {
        let f = keyframes[0].focus
        return (keyframes[0].scale, f.count >= 1 ? f[0] : 0.5, f.count >= 2 ? f[1] : 0.5)
    }
    for i in 0..<(keyframes.count - 1) {
        let k0 = keyframes[i], k1 = keyframes[i + 1]
        if lt >= k0.t && lt <= k1.t {
            let raw = clamp01((lt - k0.t) / max(1e-4, k1.t - k0.t))
            let p: Double
            switch k1.ease ?? "cubic" {
            case "spring": p = easeSpring(raw * 1.15, stiffness: 150.0, damping: 22.0)
            case "linear": p = raw
            default:       p = easeInOutCubic(raw)
            }
            let f0x = k0.focus.count >= 1 ? k0.focus[0] : 0.5, f0y = k0.focus.count >= 2 ? k0.focus[1] : 0.5
            let f1x = k1.focus.count >= 1 ? k1.focus[0] : 0.5, f1y = k1.focus.count >= 2 ? k1.focus[1] : 0.5
            return (k0.scale + (k1.scale - k0.scale) * p, f0x + (f1x - f0x) * p, f0y + (f1y - f0y) * p)
        }
    }
    let last = keyframes.last!, f = last.focus
    return (last.scale, f.count >= 1 ? f[0] : 0.5, f.count >= 2 ? f[1] : 0.5)
}

func computeVViewport(img: CGImage, frameX: CGFloat, frameY: CGFloat, frameW: CGFloat, frameH: CGFloat, scale: Double, focusX: Double, focusY: Double) -> VViewport {
    let iw = CGFloat(img.width), ih = CGFloat(img.height)
    let baseScale = max(frameW / iw, frameH / ih)
    let zw = iw * baseScale * CGFloat(scale)
    let zh = ih * baseScale * CGFloat(scale)
    var zx = (frameX + frameW / 2.0) - CGFloat(focusX) * zw
    var zy = (frameY + frameH / 2.0) - CGFloat(focusY) * zh
    zx = zw >= frameW ? min(frameX, max(frameX + frameW - zw, zx)) : frameX + (frameW - zw) / 2.0
    zy = zh >= frameH ? min(frameY, max(frameY + frameH - zh, zy)) : frameY + (frameH - zh) / 2.0
    return VViewport(frameX: frameX, frameY: frameY, frameW: frameW, frameH: frameH, imgX: zx, imgY: zy, imgW: zw, imgH: zh)
}

func drawVSpotlight(_ ctx: CGContext, vp: VViewport, ann: AnnotationSpec, lt: Double, sceneAlpha: CGFloat, theme: VTheme) {
    guard let r = ann.rect, r.count >= 4, lt >= ann.start, lt <= ann.end else { return }
    let a = CGFloat(min(smoothstep(ann.start, ann.start + 0.30, lt), 1.0 - smoothstep(ann.end - 0.25, ann.end, lt))) * sceneAlpha
    if a <= 0.01 { return }
    let (rx, ry, rw, rh) = vp.rect(r)
    let pad: CGFloat = 6.0
    let cutout = cgRect(rx - pad, ry - pad, rw + pad * 2, rh + pad * 2)
    let maskPath = CGMutablePath()
    maskPath.addRect(cgRect(vp.frameX, vp.frameY, vp.frameW, vp.frameH))
    maskPath.addRoundedRect(in: cutout, cornerWidth: 12, cornerHeight: 12)
    ctx.saveGState()
    ctx.addPath(maskPath); ctx.setFillColor(CGColor(gray: 0.02, alpha: CGFloat(ann.dim ?? 0.44) * a)); ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
    let col = resolveVColor(ann.color, defaultRGB: theme.accent, theme: theme)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 16, color: col.color(0.55 * a))
    ctx.addPath(CGPath(roundedRect: cutout, cornerWidth: 12, cornerHeight: 12, transform: nil))
    ctx.setStrokeColor(col.color(0.95 * a)); ctx.setLineWidth(3.0); ctx.strokePath()
    ctx.restoreGState()
}

func drawVHandCircle(_ ctx: CGContext, vp: VViewport, ann: AnnotationSpec, lt: Double, sceneAlpha: CGFloat, theme: VTheme) {
    guard let r = ann.rect, r.count >= 4, lt >= ann.start, lt <= ann.end else { return }
    let drawP = easeOutCubic((lt - ann.start) / 0.48)
    let a = CGFloat(1.0 - smoothstep(ann.end - 0.25, ann.end, lt)) * sceneAlpha
    if drawP <= 0.01 || a <= 0.01 { return }
    let (rx, ry, rw, rh) = vp.rect(r)
    let cx = rx + rw / 2.0, cy = ry + rh / 2.0
    let radX = max(24.0, rw * 0.56), radY = max(18.0, rh * 0.62)
    let steps = 72, totalAngle = Double.pi * 2.10, startAngle = -0.35
    let exactCount = drawP * Double(steps), fullSteps = Int(floor(exactCount)), frac = exactCount - Double(fullSteps)
    func ep(_ idxF: Double) -> CGPoint {
        let th = startAngle + (idxF / Double(steps)) * totalAngle
        let w = 1.0 + 0.032 * sin(th * 3.0 + 0.5) + 0.018 * cos(th * 2.0)
        return cgPt(cx + radX * CGFloat(cos(th) * w), cy + radY * CGFloat(sin(th) * w))
    }
    let path = CGMutablePath(); path.move(to: ep(0))
    if fullSteps > 0 { for i in 1...min(steps, fullSteps) { path.addLine(to: ep(Double(i))) } }
    if fullSteps < steps && frac > 0.001 { path.addLine(to: ep(Double(fullSteps) + frac)) }
    let col = resolveVColor(ann.color, defaultRGB: theme.warn, theme: theme)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: col.color(0.35 * a))
    ctx.addPath(path); ctx.setStrokeColor(col.color(0.95 * a)); ctx.setLineWidth(4.5); ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.strokePath()
    ctx.restoreGState()
}

func drawVHighlightBox(_ ctx: CGContext, vp: VViewport, ann: AnnotationSpec, lt: Double, sceneAlpha: CGFloat, theme: VTheme) {
    guard let r = ann.rect, r.count >= 4, lt >= ann.start, lt <= ann.end else { return }
    let pop = easeSpring((lt - ann.start) * 1.4, stiffness: 210, damping: 20)
    let a = CGFloat(min(clamp01(pop), 1.0 - smoothstep(ann.end - 0.25, ann.end, lt))) * sceneAlpha
    if a <= 0.01 { return }
    let (rx, ry, rw, rh) = vp.rect(r)
    let col = resolveVColor(ann.color, defaultRGB: theme.accent, theme: theme)
    let sc = CGFloat(0.94 + 0.06 * pop), sw = rw * sc, sh = rh * sc
    drawRoundedRect(ctx, rx + (rw - sw) / 2.0, ry + (rh - sh) / 2.0, sw, sh, r: 10, fill: col.color(0.10 * a), stroke: col.color(0.92 * a), lw: 3.2)
}

func drawVArrow(_ ctx: CGContext, vp: VViewport, ann: AnnotationSpec, lt: Double, sceneAlpha: CGFloat, theme: VTheme) {
    guard let f = ann.from, let to = ann.to, f.count >= 2, to.count >= 2, lt >= ann.start, lt <= ann.end else { return }
    let drawP = easeOutCubic((lt - ann.start) / 0.40)
    let a = CGFloat(1.0 - smoothstep(ann.end - 0.25, ann.end, lt)) * sceneAlpha
    if drawP <= 0.01 || a <= 0.01 { return }
    let (x0, y0) = vp.pt(f[0], f[1]), (x2, y2) = vp.pt(to[0], to[1])
    let cx = (x0 + x2) / 2.0 - (y2 - y0) * 0.16, cy = (y0 + y2) / 2.0 + (x2 - x0) * 0.16
    func qp(_ u: CGFloat) -> (CGFloat, CGFloat) {
        let inv = 1.0 - u; return (inv*inv*x0 + 2*inv*u*cx + u*u*x2, inv*inv*y0 + 2*inv*u*cy + u*u*y2)
    }
    let path = CGMutablePath(); let p0 = qp(0); path.move(to: cgPt(p0.0, p0.1))
    for i in 1...32 { let p = qp(CGFloat(Double(i) / 32.0 * drawP)); path.addLine(to: cgPt(p.0, p.1)) }
    let col = resolveVColor(ann.color, defaultRGB: theme.warn, theme: theme)
    ctx.saveGState(); ctx.addPath(path); ctx.setStrokeColor(col.color(0.95 * a)); ctx.setLineWidth(4.0); ctx.setLineCap(.round); ctx.strokePath()
    if drawP > 0.72 {
        let tip = qp(CGFloat(drawP)), prev = qp(max(0.0, CGFloat(drawP) - 0.06)), ang = atan2(tip.1 - prev.1, tip.0 - prev.0), hl: CGFloat = 18.0
        let hp = CGMutablePath()
        hp.move(to: cgPt(tip.0 - hl * cos(ang - 0.48), tip.1 - hl * sin(ang - 0.48)))
        hp.addLine(to: cgPt(tip.0, tip.1))
        hp.addLine(to: cgPt(tip.0 - hl * cos(ang + 0.48), tip.1 - hl * sin(ang + 0.48)))
        ctx.addPath(hp); ctx.setStrokeColor(col.color(0.95 * CGFloat((drawP - 0.72) / 0.28) * a)); ctx.strokePath()
    }
    ctx.restoreGState()
}

func drawVCallout(_ ctx: CGContext, vp: VViewport, ann: AnnotationSpec, lt: Double, sceneAlpha: CGFloat, theme: VTheme) {
    guard let txt = ann.text, lt >= ann.start, lt <= ann.end else { return }
    let pop = easeSpring((lt - ann.start) * 1.45, stiffness: 220, damping: 20)
    let a = CGFloat(min(clamp01(pop), 1.0 - smoothstep(ann.end - 0.25, ann.end, lt))) * sceneAlpha
    if a <= 0.01 { return }
    let ax: CGFloat, ay: CGFloat
    if let anc = ann.anchor, anc.count >= 2 { (ax, ay) = vp.pt(anc[0], anc[1]) }
    else if let r = ann.rect, r.count >= 4 { let (rx, ry, rw, _) = vp.rect(r); ax = rx + rw / 2.0; ay = ry }
    else { return }
    let font = makeFont("PingFangSC-Semibold", size: 22, weight: .semibold)
    let pw = min(vp.frameW - 32, measureW(txt, font: font) + 42), ph: CGFloat = 46, gap: CGFloat = 28
    var px = ax - pw / 2.0, py = ay - gap - ph
    let side = ann.side ?? "top"
    if side == "bottom" { py = ay + gap }
    else if side == "left" { px = ax - gap - pw; py = ay - ph / 2.0 }
    else if side == "right" { px = ax + gap; py = ay - ph / 2.0 }
    px = max(vp.frameX + 16, min(vp.frameX + vp.frameW - pw - 16, px))
    py = max(vp.frameY + 14, min(vp.frameY + vp.frameH - ph - 14, py))
    let liftY: CGFloat = CGFloat((1.0 - pop) * 12.0)
    py += (side == "bottom" ? -liftY : liftY)
    let col = resolveVColor(ann.color, defaultRGB: theme.accent, theme: theme)
    let cAx = max(vp.frameX + 8, min(vp.frameX + vp.frameW - 8, ax))
    let cAy = max(vp.frameY + 8, min(vp.frameY + vp.frameH - 8, ay))
    let lineEndX = max(px + 18, min(px + pw - 18, cAx))
    let lineEndY = (py + ph < cAy) ? (py + ph) : ((py > cAy) ? py : (py + ph / 2.0))
    ctx.saveGState()
    ctx.setStrokeColor(col.color(0.90 * a)); ctx.setLineWidth(2.4); ctx.move(to: cgPt(cAx, cAy)); ctx.addLine(to: cgPt(lineEndX, lineEndY)); ctx.strokePath()
    ctx.setFillColor(col.color(0.28 * a)); ctx.fillEllipse(in: cgRect(cAx - 9, cAy - 9, 18, 18))
    ctx.setFillColor(col.color(1.0 * a)); ctx.fillEllipse(in: cgRect(cAx - 4.5, cAy - 4.5, 9, 9))
    ctx.restoreGState()
    drawRoundedRect(ctx, px, py, pw, ph, r: 23, fill: theme.bgDark.color(0.94 * a), stroke: col.color(0.90 * a), lw: 2.0, shA: 0.28 * a, shB: 18, shY: -6)
    drawText(ctx, txt, x: px + pw / 2.0, yTop: py + 9, font: font, color: cIvoryW.ns(1.0), align: "center", alpha: a)
}

func drawVCursor(_ ctx: CGContext, vp: VViewport, keyframes: [CursorKeyframe], lt: Double, sceneAlpha: CGFloat, theme: VTheme) {
    guard !keyframes.isEmpty, lt >= keyframes[0].t else { return }
    var nx = keyframes[0].pos[0], ny = keyframes[0].pos[1], hidden = keyframes[0].hide ?? false
    if keyframes.count > 1 {
        if lt >= keyframes.last!.t { nx = keyframes.last!.pos[0]; ny = keyframes.last!.pos[1]; hidden = keyframes.last!.hide ?? false }
        else {
            for i in 0..<(keyframes.count - 1) {
                let k0 = keyframes[i], k1 = keyframes[i + 1]
                if lt >= k0.t && lt <= k1.t {
                    hidden = k0.hide ?? false
                    let u = easeInOutCubic((lt - k0.t) / max(1e-4, k1.t - k0.t)), inv = 1.0 - u
                    let x0 = k0.pos[0], y0 = k0.pos[1], x1 = k1.pos[0], y1 = k1.pos[1]
                    let cx = (x0 + x1) * 0.5 - (y1 - y0) * 0.10, cy = (y0 + y1) * 0.5 + (x1 - x0) * 0.10
                    nx = inv*inv*x0 + 2*inv*u*cx + u*u*x1; ny = inv*inv*y0 + 2*inv*u*cy + u*u*y1
                    break
                }
            }
        }
    }
    if hidden { return }
    let a = CGFloat(smoothstep(keyframes[0].t, keyframes[0].t + 0.18, lt)) * sceneAlpha
    if a <= 0.01 { return }
    let (px, py) = vp.pt(nx, ny)
    var pressScale: CGFloat = 1.0
    for k in keyframes where (k.click ?? false) {
        let dt = lt - k.t
        if dt >= 0.0 && dt <= 0.50 {
            let rp = easeOutCubic(dt / 0.48), ra = CGFloat(1.0 - rp) * a
            let (rx, ry) = vp.pt(k.pos[0], k.pos[1])
            let r1 = CGFloat(10.0 + rp * 44.0), r2 = CGFloat(6.0 + rp * 26.0)
            ctx.saveGState()
            ctx.setStrokeColor(theme.accent.color(0.90 * ra)); ctx.setLineWidth(3.0); ctx.strokeEllipse(in: cgRect(rx - r1, ry - r1, r1 * 2, r1 * 2))
            ctx.setFillColor(theme.accent.color(0.24 * ra)); ctx.fillEllipse(in: cgRect(rx - r2, ry - r2, r2 * 2, r2 * 2))
            ctx.restoreGState()
            if dt < 0.18 { pressScale = CGFloat(1.0 - 0.18 * sin((dt / 0.18) * Double.pi)) }
        }
    }
    let s: CGFloat = 1.45 * pressScale
    let pts: [(CGFloat, CGFloat)] = [(0, 0), (0, 22), (5.2, 17.2), (8.8, 25.0), (12.0, 23.5), (8.4, 15.8), (15.2, 15.8)]
    let path = CGMutablePath(); path.move(to: cgPt(px, py))
    for p in pts.dropFirst() { path.addLine(to: cgPt(px + p.0 * s, py + p.1 * s)) }
    path.closeSubpath()
    ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 2, height: -4), blur: 8, color: CGColor(gray: 0.0, alpha: 0.36 * a)); ctx.addPath(path); ctx.setFillColor(CGColor(gray: 0.06, alpha: a)); ctx.fillPath(); ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(path); ctx.setStrokeColor(CGColor(gray: 1.0, alpha: a)); ctx.setLineWidth(2.4); ctx.setLineJoin(.round); ctx.strokePath(); ctx.restoreGState()
}

// Fonts (Swiss Editorial Scale Contrast)
let fDispXL  = makeFont("PingFangSC-Semibold", size: 76, weight: .semibold)
let fDispLg  = makeFont("PingFangSC-Semibold", size: 60, weight: .semibold)
let fDispMd  = makeFont("PingFangSC-Semibold", size: 42, weight: .semibold)
let fSub     = makeFont("PingFangSC-Regular", size: 30, weight: .regular)
let fBody    = makeFont("PingFangSC-Regular", size: 25, weight: .regular)
let fMono    = makeFont("Menlo-Bold", size: 19, weight: .bold)
let fBentoN  = makeFont("SFProDisplay-Bold", size: 78, weight: .bold)
let fUrl     = makeFont("Menlo-Bold", size: 30, weight: .bold)
let fCap     = makeFont("PingFangSC-Medium", size: 30, weight: .medium)
let cIvoryW  = RGB(r: 0.985, g: 0.982, b: 0.968)

guard CommandLine.arguments.count >= 5 else {
    print("Usage: promo_engine_vertical <storyboard.json> <subtitles.json> <bgm.wav> <out.mp4>"); exit(1)
}
let sb = try JSONDecoder().decode(VStoryboard.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let cues = try JSONDecoder().decode(SubFile.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))).cues
let bgmPath = CommandLine.arguments[3]
let outPath = CommandLine.arguments[4]
let theme = resolveVTheme(sb.theme)
let totalFrames = Int(round(sb.duration_sec * Double(FPS)))
for sc in sb.scenes { if let p = sc.image { _ = loadImg(p) } }

// Safe Margins: x in [72 .. 980] (leaves 100px on right for TikTok/XHS icons), y in [205 .. 1465]
let LX: CGFloat = 76
let RX: CGFloat = 972
let CW: CGFloat = RX - LX // 896px clean asymmetric Swiss column!

func drawHeaderGrid(_ ctx: CGContext, t: Double, sc: VScene, idx: Int, dark: Bool) {
    let lineC = dark ? theme.hairlineDark.color(0.9) : theme.hairlineLight.color(0.9)
    // Minimal progress hairline at y=184 (below status bar)
    fillRect(ctx, LX, 184, CW, 2, lineC)
    fillRect(ctx, LX, 184, CW * CGFloat(clamp01(t / sb.duration_sec)), 3, (dark ? theme.accentSoft : theme.accent).color(1.0))

    drawText(ctx, sb.brand_wordmark, x: LX, yTop: 204, font: fMono, color: (dark ? theme.accentSoft : theme.muted).ns(0.92))
    let rightTag = sc.index_label ?? String(format: "%02d / %02d", idx + 1, sb.scenes.count)
    drawText(ctx, rightTag, x: RX, yTop: 204, font: fMono, color: (dark ? cIvoryW : theme.ink).ns(0.85), align: "right")
    fillRect(ctx, LX, 240, CW, 1, lineC)
}

func renderVScene(_ ctx: CGContext, sc: VScene, idx: Int, t: Double) {
    let lt = (idx == 0) ? (t - sc.start + 0.45) : (t - sc.start)
    let dur = max(0.5, sc.end - sc.start)
    let dark = sc.dark ?? (sb.theme == "linear_noir")
    let bg = dark ? theme.bgDark : theme.bgLight
    let ink = dark ? cIvoryW : theme.ink
    let muted = dark ? cIvoryW : theme.muted
    let card = dark ? theme.cardDark : theme.cardLight
    let line = dark ? theme.hairlineDark : theme.hairlineLight

    fillRect(ctx, 0, 0, CGFloat(W), CGFloat(H), bg.color())
    if dark {
        drawAmbientGlow(ctx, cx: CGFloat(W) * 0.5, cyTop: 420, radius: 620, rgb: theme.accentSoft, alpha: 0.14)
    }

    switch sc.kind {
    case "v_editorial_hook":
        let p1 = easeOutCubic(lt / 0.55)
        let p2 = easeOutCubic((lt - 0.35) / 0.60)
        if let h1 = sc.headline {
            drawText(ctx, h1, x: LX, yTop: 310 + CGFloat((1-p1)*30), font: fDispXL, color: ink.ns(0.98), alpha: CGFloat(p1))
        }
        if let h2 = sc.headline2 {
            drawText(ctx, h2, x: LX, yTop: 418 + CGFloat((1-p2)*30), font: fDispXL, color: (dark ? theme.accentSoft : theme.accent).ns(1.0), alpha: CGFloat(p2))
        }
        fillRect(ctx, LX, 548, 96 * CGFloat(p2), 6, theme.accent.color(CGFloat(p2)))
        if let sub = sc.subtitle {
            drawText(ctx, sub, x: LX, yTop: 586, font: fSub, color: muted.ns(dark ? 0.78 : 1.0), alpha: CGFloat(p2))
        }
        if let bullets = sc.bullets {
            for (bi, b) in bullets.prefix(4).enumerated() {
                let bp = easeSpring(lt - (0.75 + Double(bi) * 0.22))
                if bp <= 0.01 { continue }
                let by: CGFloat = 710 + CGFloat(bi) * 140 + CGFloat((1-bp)*24)
                fillRect(ctx, LX, by, CW, 1, line.color(0.9 * bp))
                drawText(ctx, String(format: "0%d", bi + 1), x: LX, yTop: by + 34, font: fMono, color: theme.accent.ns(1.0), alpha: CGFloat(bp))
                drawText(ctx, b, x: LX + 64, yTop: by + 26, font: makeFont("PingFangSC-Medium", size: 32, weight: .medium), color: ink.ns(0.94), alpha: CGFloat(bp))
            }
        }

    case "v_hero_object":
        let p = easeOutCubic(lt / 0.65)
        if let h1 = sc.headline {
            drawText(ctx, h1, x: LX, yTop: 282 + CGFloat((1-p)*20), font: fDispLg, color: ink.ns(1.0), alpha: CGFloat(p))
        }
        if let sub = sc.subtitle {
            drawText(ctx, sub, x: LX, yTop: 368, font: fSub, color: muted.ns(dark ? 0.76 : 1.0), alpha: CGFloat(p))
        }
        if let imgPath = sc.image {
            let img = loadImg(imgPath)
            let isPortrait = img.height > img.width
            let floatY = CGFloat(sin(lt * 1.5) * 6.0)
            let bx: CGFloat = isPortrait ? 245 : LX
            let bw: CGFloat = isPortrait ? 550 : CW
            let by: CGFloat = 456 + CGFloat((1-p)*44) + floatY
            let bh: CGFloat = 840
            if isPortrait {
                // Studio device/book floating frame
                drawRoundedRect(ctx, bx, by, bw, bh, r: 34, fill: card.color(CGFloat(p)), stroke: line.color(CGFloat(p)), lw: 2.0, shA: dark ? 0.35 * CGFloat(p) : 0.16 * CGFloat(p), shB: 48, shY: -22)
                drawImgFit(ctx, img, x: bx + 12, yTop: by + 12, w: bw - 24, h: bh - 24, radius: 24, alpha: CGFloat(p))
            } else {
                drawRoundedRect(ctx, bx, by + 40, bw, 720, r: 24, fill: card.color(CGFloat(p)), stroke: line.color(CGFloat(p)), lw: 1.5, shA: 0.14 * CGFloat(p), shB: 36, shY: -16)
                drawImgFit(ctx, img, x: bx + 14, yTop: by + 54, w: bw - 28, h: 692, zoom: 1.0 + CGFloat(clamp01(lt/dur))*0.04, radius: 16, alpha: CGFloat(p))
            }
        }

    case "v_diagram_pan":
        let p = easeOutCubic(lt / 0.50)
        if let h1 = sc.headline {
            drawText(ctx, h1, x: LX, yTop: 282, font: fDispMd, color: ink.ns(1.0), alpha: CGFloat(p))
        }
        if let sub = sc.subtitle {
            drawText(ctx, sub, x: LX, yTop: 348, font: fBody, color: muted.ns(dark ? 0.78 : 1.0), alpha: CGFloat(p))
        }
        // Tall crisp gallery viewport panning smoothly across wide 4K diagram/screenshot
        let gy: CGFloat = 420, gh: CGFloat = 880
        drawRoundedRect(ctx, LX, gy, CW, gh, r: 24, fill: card.color(CGFloat(p)), stroke: line.color(CGFloat(p)), lw: 1.5, shA: 0.12 * CGFloat(p), shB: 32, shY: -14)
        if let imgPath = sc.image {
            let img = loadImg(imgPath)
            let inX = LX + 16, inY = gy + 16, inW = CW - 32, inH = gh - 32
            let hasDirector = (sc.camera != nil) || (sc.cursor != nil) || (sc.annotations != nil)
            if hasDirector {
                let cam = sampleVCamera(sc.camera ?? [], lt: lt)
                let vp = computeVViewport(img: img, frameX: inX, frameY: inY, frameW: inW, frameH: inH, scale: cam.scale, focusX: cam.fx, focusY: cam.fy)
                ctx.saveGState()
                ctx.addPath(CGPath(roundedRect: cgRect(inX, inY, inW, inH), cornerWidth: 16, cornerHeight: 16, transform: nil)); ctx.clip()
                ctx.setAlpha(CGFloat(p)); ctx.interpolationQuality = .high
                ctx.draw(img, in: cgRect(vp.imgX, vp.imgY, vp.imgW, vp.imgH))
                ctx.setAlpha(1.0)
                if let anns = sc.annotations {
                    for ann in anns where ann.type == "spotlight" { drawVSpotlight(ctx, vp: vp, ann: ann, lt: lt, sceneAlpha: CGFloat(p), theme: theme) }
                    for ann in anns where ann.type == "box"       { drawVHighlightBox(ctx, vp: vp, ann: ann, lt: lt, sceneAlpha: CGFloat(p), theme: theme) }
                    for ann in anns where ann.type == "circle"    { drawVHandCircle(ctx, vp: vp, ann: ann, lt: lt, sceneAlpha: CGFloat(p), theme: theme) }
                    for ann in anns where ann.type == "arrow"     { drawVArrow(ctx, vp: vp, ann: ann, lt: lt, sceneAlpha: CGFloat(p), theme: theme) }
                }
                if let cur = sc.cursor {
                    drawVCursor(ctx, vp: vp, keyframes: cur, lt: lt, sceneAlpha: CGFloat(p), theme: theme)
                }
                ctx.restoreGState()
                if let anns = sc.annotations {
                    for ann in anns where ann.type == "callout"   { drawVCallout(ctx, vp: vp, ann: ann, lt: lt, sceneAlpha: CGFloat(p), theme: theme) }
                }
            } else {
                let panP = easeInOutCubic(clamp01((lt - 0.2) / max(0.5, dur - 0.5)))
                drawImgCoverPan(ctx, img, x: inX, yTop: inY, w: inW, h: inH, panProg: panP, radius: 16, alpha: CGFloat(p))
            }
        }

    case "v_bento_grid":
        let p = easeOutCubic(lt / 0.55)
        if let h1 = sc.headline {
            drawText(ctx, h1, x: LX, yTop: 280, font: fDispLg, color: ink.ns(1.0), alpha: CGFloat(p))
        }
        if let sub = sc.subtitle {
            drawText(ctx, sub, x: LX, yTop: 364, font: fSub, color: muted.ns(dark ? 0.78 : 1.0), alpha: CGFloat(p))
        }
        if let tiles = sc.tiles {
            // Asymmetric Apple Bento Layout inside [LX..RX, y: 446..1310]
            let gap: CGFloat = 24
            let halfW: CGFloat = (CW - gap) / 2
            let rects: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                (LX, 446, CW, 276),                                 // Top wide hero tile
                (LX, 446 + 276 + gap, halfW, 290),                  // Mid-left tile
                (LX + halfW + gap, 446 + 276 + gap, halfW, 290),    // Mid-right tile
                (LX, 446 + 276 + 290 + gap * 2, CW, 240)            // Bottom wide tile
            ]
            for (ti, tile) in tiles.prefix(4).enumerated() {
                let tp = easeSpring(lt - (0.18 + Double(ti) * 0.18))
                if tp <= 0.01 { continue }
                let (tx, ty0, tw, th) = rects[ti]
                let ty = ty0 + CGFloat((1 - tp) * 32)
                let highlight = (ti == 0)
                let fillC = highlight ? (dark ? theme.cardDark : theme.bgDark).color(CGFloat(tp)) : card.color(CGFloat(tp))
                let tInk = highlight ? cIvoryW : ink
                let tMut = highlight ? cIvoryW : muted
                drawRoundedRect(ctx, tx, ty, tw, th, r: 26, fill: fillC, stroke: highlight ? theme.accentSoft.color(0.3 * tp) : line.color(CGFloat(tp)), lw: 1.5, shA: highlight ? 0.20 * CGFloat(tp) : 0.07 * CGFloat(tp), shB: 28, shY: -10)
                if let tag = tile.tag {
                    drawText(ctx, tag, x: tx + 32, yTop: ty + 28, font: fMono, color: (highlight ? theme.accentSoft : theme.accent).ns(1.0), alpha: CGFloat(tp))
                }
                if let big = tile.big {
                    drawText(ctx, big, x: tx + 32, yTop: ty + 68, font: fBentoN, color: (highlight ? cIvoryW : theme.accent).ns(1.0), alpha: CGFloat(tp))
                    drawText(ctx, tile.title, x: tx + 32, yTop: ty + 168, font: makeFont("PingFangSC-Semibold", size: 30, weight: .semibold), color: tInk.ns(1.0), alpha: CGFloat(tp))
                    drawText(ctx, tile.desc, x: tx + 32, yTop: ty + 214, font: fBody, color: tMut.ns(highlight ? 0.78 : 1.0), alpha: CGFloat(tp))
                } else {
                    drawText(ctx, tile.title, x: tx + 32, yTop: ty + 76, font: makeFont("PingFangSC-Semibold", size: 34, weight: .semibold), color: tInk.ns(1.0), alpha: CGFloat(tp))
                    drawText(ctx, tile.desc, x: tx + 32, yTop: ty + 136, font: fBody, color: tMut.ns(highlight ? 0.78 : 1.0), alpha: CGFloat(tp))
                }
            }
        }

    case "v_cta_poster":
        let p = easeOutCubic(lt / 0.60)
        if let imgPath = sc.image {
            let bw: CGFloat = 340, bh: CGFloat = 460
            let bx = (CGFloat(W) - bw) / 2
            let by: CGFloat = 310 + CGFloat((1-p)*30) + CGFloat(sin(lt*1.5)*4)
            drawRoundedRect(ctx, bx, by, bw, bh, r: 22, fill: cIvoryW.color(CGFloat(p)), stroke: theme.accentSoft.color(0.4*p), lw: 1.5, shA: 0.35*CGFloat(p), shB: 42, shY: -18)
            drawImgFit(ctx, loadImg(imgPath), x: bx + 8, yTop: by + 8, w: bw - 16, h: bh - 16, radius: 16, alpha: CGFloat(p))
        }
        if let h1 = sc.headline {
            drawText(ctx, h1, x: CGFloat(W)/2, yTop: 830, font: fDispLg, color: (dark ? cIvoryW : theme.ink).ns(1.0), align: "center", alpha: CGFloat(p))
        }
        if let sub = sc.subtitle {
            drawText(ctx, sub, x: CGFloat(W)/2, yTop: 924, font: fSub, color: (dark ? theme.accentSoft : theme.accent).ns(0.95), align: "center", alpha: CGFloat(p))
        }
        if let url = sc.url {
            let uw = max(560, measureW(url, font: fUrl) + 100)
            let ux = (CGFloat(W) - uw) / 2
            let uy: CGFloat = 1030 + CGFloat((1-p)*20)
            drawRoundedRect(ctx, ux, uy, uw, 84, r: 42, fill: (dark ? cIvoryW : theme.accent).color(CGFloat(p)), stroke: theme.accentSoft.color(CGFloat(p)), lw: 2.0, shA: 0.25*CGFloat(p))
            drawText(ctx, url, x: CGFloat(W)/2, yTop: uy + 24, font: fUrl, color: (dark ? theme.bgDark : cIvoryW).ns(1.0), align: "center", alpha: CGFloat(p))
        }
        if let ft = sc.footer {
            drawText(ctx, ft, x: CGFloat(W)/2, yTop: 1166, font: fBody, color: (dark ? cIvoryW : theme.muted).ns(0.85), align: "center", alpha: CGFloat(p))
        }

    default: break
    }

    if sc.transition == "ink_wipe", t >= sc.end - 0.36 {
        let wp = easeInOutCubic((t - (sc.end - 0.36)) / 0.36)
        fillRect(ctx, 0, 0, CGFloat(W), CGFloat(H) * CGFloat(wp), (dark ? theme.bgLight : theme.bgDark).color())
    }
    drawHeaderGrid(ctx, t: t, sc: sc, idx: idx, dark: dark)
}

func drawVSubtitle(_ ctx: CGContext, t: Double, dark: Bool) {
    guard let cue = cues.first(where: { t >= $0.start && t <= $0.end }) else { return }
    let a = CGFloat(min(smoothstep(cue.start, cue.start + 0.12, t), 1.0 - smoothstep(cue.end - 0.12, cue.end, t)))
    if a <= 0.01 { return }
    let tw = measureW(cue.text, font: fCap)
    let pw = min(CW, tw + 68), ph: CGFloat = 66
    let px = (CGFloat(W) - pw) / 2 - 20 // subtly shifted left to clear right-side social icons
    let py: CGFloat = 1380               // strictly ABOVE 450px bottom UI chrome!
    drawRoundedRect(ctx, px, py, pw, ph, r: 33, fill: (dark ? theme.cardDark : theme.bgDark).color(0.92 * a), stroke: theme.accentSoft.color(0.35 * a), lw: 1.4, shA: 0.22 * a)
    drawText(ctx, cue.text, x: px + pw / 2, yTop: py + 13, font: fCap, color: cIvoryW.ns(1.0), align: "center", alpha: a)
}

// Fast Sub-Second Single-Frame Preview (--preview-at <sec> <out.png>)
if let pIdx = CommandLine.arguments.firstIndex(of: "--preview-at"), pIdx + 2 < CommandLine.arguments.count {
    let pt = Double(CommandLine.arguments[pIdx + 1]) ?? 0.0
    let pngOut = CommandLine.arguments[pIdx + 2]
    let bpr = W * 4
    let rawBuf = UnsafeMutableRawPointer.allocate(byteCount: bpr * H, alignment: 64)
    defer { rawBuf.deallocate() }
    let ctx = CGContext(data: rawBuf, width: W, height: H, bitsPerComponent: 8, bytesPerRow: bpr,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
    let idx = sb.scenes.firstIndex(where: { pt >= $0.start && pt < $0.end }) ?? (sb.scenes.count - 1)
    let sc = sb.scenes[idx]
    renderVScene(ctx, sc: sc, idx: idx, t: pt)
    drawVSubtitle(ctx, t: pt, dark: sc.dark ?? (sb.theme == "linear_noir"))
    let url = URL(fileURLWithPath: (pngOut as NSString).expandingTildeInPath)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
    print("Preview frame @ \(pt)s -> \(pngOut)")
    exit(0)
}

try FileManager.default.createDirectory(at: URL(fileURLWithPath: outPath).deletingLastPathComponent(), withIntermediateDirectories: true)
let ff = Process()
ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
ff.arguments = [
    "-y", "-hide_banner", "-loglevel", "error",
    "-f", "rawvideo", "-vcodec", "rawvideo", "-pix_fmt", "bgra", "-s", "\(W)x\(H)", "-r", "\(FPS)", "-i", "-",
    "-i", bgmPath, "-map", "0:v:0", "-map", "1:a:0",
    "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p",
    "-x264-params", "colorprim=bt709:transfer=bt709:colormatrix=bt709",
    "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-color_range", "tv",
    "-c:a", "aac", "-ar", "48000", "-b:a", "192k", "-shortest", "-movflags", "+faststart", outPath
]
let pipe = Pipe(); ff.standardInput = pipe; try ff.run()
let bpr = W * 4
let rawBuf = UnsafeMutableRawPointer.allocate(byteCount: bpr * H, alignment: 64)
defer { rawBuf.deallocate() }
let ctx = CGContext(data: rawBuf, width: W, height: H, bitsPerComponent: 8, bytesPerRow: bpr,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!

print("Rendering VERTICAL 9:16 \(sb.product) [\(sb.theme)] \(totalFrames) frames -> \(outPath)")
for f in 0..<totalFrames {
    let t = Double(f) / Double(FPS)
    autoreleasepool {
        let idx = sb.scenes.firstIndex(where: { t >= $0.start && t < $0.end }) ?? (sb.scenes.count - 1)
        let sc = sb.scenes[idx]
        renderVScene(ctx, sc: sc, idx: idx, t: t)
        drawVSubtitle(ctx, t: t, dark: sc.dark ?? (sb.theme == "linear_noir"))
    }
    pipe.fileHandleForWriting.write(Data(bytesNoCopy: rawBuf, count: bpr * H, deallocator: .none))
}
pipe.fileHandleForWriting.closeFile(); ff.waitUntilExit()
guard ff.terminationStatus == 0 else { fatalError("FFmpeg exited \(ff.terminationStatus)") }
print("Done: \(outPath)")
