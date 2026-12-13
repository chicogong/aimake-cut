import Foundation
import CoreGraphics
import CoreText
import ImageIO
import AppKit

// Universal Data-Driven 1080p30 Promo Video Engine (promo-studio / Aimake Studio)
// Usage: promo_engine <storyboard.json> <subtitles.json> <bgm.wav> <output.mp4> [--no-burn-subs]

let W = 1920
let H = 1080
let FPS = 30

// MARK: - Schema
struct CardItem: Decodable {
    let title: String
    let desc: String
}

struct MetricItem: Decodable {
    let target: Int
    let unit: String
    let title: String
    let desc: String
}

struct CameraKeyframe: Decodable {
    let t: Double
    let scale: Double
    let focus: [Double]       // [nx, ny] normalized 0..1 on image
    let ease: String?         // cubic | spring | linear
}

struct CursorKeyframe: Decodable {
    let t: Double
    let pos: [Double]         // [nx, ny] normalized 0..1 on image
    let click: Bool?
    let hide: Bool?
}

struct AnnotationSpec: Decodable {
    let type: String          // spotlight | circle | box | arrow | callout
    let start: Double
    let end: Double
    let rect: [Double]?       // [x, y, w, h] normalized 0..1 on image
    let from: [Double]?       // [nx, ny] for arrow
    let to: [Double]?         // [nx, ny] for arrow
    let anchor: [Double]?     // [nx, ny] for callout
    let text: String?
    let side: String?         // top | bottom | left | right
    let color: String?        // accent | warn | soft | white
    let dim: Double?          // spotlight dim opacity (default 0.45)
}

struct SceneSpec: Decodable {
    let start: Double
    let end: Double
    let kind: String          // hook_cards | hero_split | screenshot_stage | dual_device | metrics_evidence | cta_close
    let dark: Bool?
    let eyebrow: String?
    let headline: String?
    let headline2: String?
    let subtitle: String?
    let image: String?
    let image2: String?
    let chapter: String?
    let transition: String?   // ink_wipe | paper_slide | cross_dissolve | snap_cut
    let cards: [CardItem]?
    let metrics: [MetricItem]?
    let pills: [String]?
    let url: String?
    let footer: String?
    let camera: [CameraKeyframe]?
    let cursor: [CursorKeyframe]?
    let annotations: [AnnotationSpec]?
}

struct Storyboard: Decodable {
    let product: String
    let brand_wordmark: String
    let theme: String         // editorial_ivory | apple_light | studio_dark | warm_indigo
    let style: String?        // classic | cinema (default: classic)
    let duration_sec: Double
    let scenes: [SceneSpec]
}

struct SubtitleCue: Decodable {
    let id: Int
    let start: Double
    let end: Double
    let text: String
}

struct SubtitleFile: Decodable {
    let cues: [SubtitleCue]
}

// MARK: - Easing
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
func easeInOutCubic(_ t: Double) -> Double {
    let x = clamp01(t)
    return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
}
func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = clamp01((x - a) / max(1e-6, b - a))
    return t * t * (3.0 - 2.0 * t)
}

// MARK: - Theme Palette
struct RGB {
    let r: CGFloat, g: CGFloat, b: CGFloat
    func color(_ a: CGFloat = 1.0) -> CGColor {
        CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])!
    }
    func ns(_ a: CGFloat = 1.0) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
}

struct Theme {
    let bgLight: RGB
    let bgDark: RGB
    let bgDarkCard: RGB
    let cardLight: RGB
    let ink: RGB
    let muted: RGB
    let accent: RGB
    let accentSoft: RGB
    let accentTint: RGB
    let warn: RGB
    let borderLight: RGB
}

func resolveTheme(_ name: String) -> Theme {
    switch name {
    case "apple_light":
        return Theme(
            bgLight:     RGB(r: 0.965, g: 0.973, b: 0.984), // #F6F8FB
            bgDark:      RGB(r: 0.067, g: 0.094, b: 0.145), // #111825
            bgDarkCard:  RGB(r: 0.102, g: 0.141, b: 0.212),
            cardLight:   RGB(r: 1.0, g: 1.0, b: 1.0),
            ink:         RGB(r: 0.075, g: 0.102, b: 0.149),
            muted:       RGB(r: 0.365, g: 0.412, b: 0.486),
            accent:      RGB(r: 0.000, g: 0.443, b: 0.890), // #0071E3 Apple Blue
            accentSoft:  RGB(r: 0.380, g: 0.690, b: 0.980),
            accentTint:  RGB(r: 0.902, g: 0.949, b: 0.996),
            warn:        RGB(r: 0.922, g: 0.345, b: 0.286),
            borderLight: RGB(r: 0.855, g: 0.882, b: 0.918)
        )
    case "studio_dark":
        return Theme(
            bgLight:     RGB(r: 0.055, g: 0.075, b: 0.114), // Dark-first theme
            bgDark:      RGB(r: 0.043, g: 0.059, b: 0.090), // #0B0F17
            bgDarkCard:  RGB(r: 0.086, g: 0.118, b: 0.173), // #161E2C
            cardLight:   RGB(r: 0.098, g: 0.133, b: 0.196),
            ink:         RGB(r: 0.945, g: 0.961, b: 0.984),
            muted:       RGB(r: 0.580, g: 0.655, b: 0.745),
            accent:      RGB(r: 0.133, g: 0.773, b: 0.576), // #22C593 Emerald Cyan
            accentSoft:  RGB(r: 0.350, g: 0.870, b: 0.760),
            accentTint:  RGB(r: 0.078, g: 0.200, b: 0.180),
            warn:        RGB(r: 0.961, g: 0.545, b: 0.251), // Amber
            borderLight: RGB(r: 0.180, g: 0.235, b: 0.320)
        )
    case "warm_indigo":
        return Theme(
            bgLight:     RGB(r: 0.976, g: 0.973, b: 0.957), // #F9F8F4
            bgDark:      RGB(r: 0.102, g: 0.145, b: 0.294), // #1A254B Deep Indigo
            bgDarkCard:  RGB(r: 0.141, g: 0.196, b: 0.380),
            cardLight:   RGB(r: 1.0, g: 1.0, b: 1.0),
            ink:         RGB(r: 0.106, g: 0.137, b: 0.220),
            muted:       RGB(r: 0.365, g: 0.404, b: 0.494),
            accent:      RGB(r: 0.184, g: 0.345, b: 0.820), // #2F58D1
            accentSoft:  RGB(r: 0.545, g: 0.675, b: 0.976),
            accentTint:  RGB(r: 0.914, g: 0.937, b: 0.996),
            warn:        RGB(r: 0.886, g: 0.443, b: 0.286),
            borderLight: RGB(r: 0.863, g: 0.875, b: 0.910)
        )
    default: // editorial_ivory
        return Theme(
            bgLight:     RGB(r: 0.980, g: 0.976, b: 0.957), // #FAF9F4
            bgDark:      RGB(r: 0.078, g: 0.208, b: 0.169), // #14352B
            bgDarkCard:  RGB(r: 0.055, g: 0.157, b: 0.125),
            cardLight:   RGB(r: 1.0, g: 1.0, b: 1.0),
            ink:         RGB(r: 0.110, g: 0.165, b: 0.165),
            muted:       RGB(r: 0.310, g: 0.390, b: 0.370),
            accent:      RGB(r: 0.078, g: 0.208, b: 0.169),
            accentSoft:  RGB(r: 0.560, g: 0.770, b: 0.660),
            accentTint:  RGB(r: 0.902, g: 0.949, b: 0.925),
            warn:        RGB(r: 0.878, g: 0.427, b: 0.294),
            borderLight: RGB(r: 0.855, g: 0.875, b: 0.860)
        )
    }
}

// MARK: - Drawing Primitives
func cgRect(_ x: CGFloat, _ yTop: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: CGFloat(H) - yTop - h, width: w, height: h)
}
func fillRect(_ ctx: CGContext, _ x: CGFloat, _ yTop: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: CGColor) {
    ctx.setFillColor(color)
    ctx.fill(cgRect(x, yTop, w, h))
}
func drawRoundedRect(_ ctx: CGContext, _ x: CGFloat, _ yTop: CGFloat, _ w: CGFloat, _ h: CGFloat, radius: CGFloat, fill: CGColor?, stroke: CGColor? = nil, lineWidth: CGFloat = 1.5, shadowAlpha: CGFloat = 0.0, shadowBlur: CGFloat = 24.0, shadowY: CGFloat = -10.0) {
    let rect = cgRect(x, yTop, w, h)
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    if shadowAlpha > 0 {
        ctx.setShadow(offset: CGSize(width: 0, height: shadowY), blur: shadowBlur, color: CGColor(gray: 0.02, alpha: shadowAlpha))
    }
    if let f = fill {
        ctx.addPath(path); ctx.setFillColor(f); ctx.fillPath()
    }
    ctx.restoreGState()
    if let s = stroke {
        ctx.saveGState(); ctx.addPath(path); ctx.setStrokeColor(s); ctx.setLineWidth(lineWidth); ctx.strokePath(); ctx.restoreGState()
    }
}
func makeFont(_ name: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
    NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
}
func measureText(_ text: String, font: NSFont) -> CGSize {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    let b = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
    return CGSize(width: ceil(b.width), height: ceil(b.height))
}
func drawText(_ ctx: CGContext, _ text: String, x: CGFloat, yTop: CGFloat, font: NSFont, color: NSColor, align: String = "left", alpha: CGFloat = 1.0) {
    guard alpha > 0.005 else { return }
    let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color.withAlphaComponent(color.alphaComponent * alpha)])
    let line = CTLineCreateWithAttributedString(attr)
    var asc: CGFloat = 0, desc: CGFloat = 0, lead: CGFloat = 0
    let w = CGFloat(CTLineGetTypographicBounds(line, &asc, &desc, &lead))
    var dx = x
    if align == "center" { dx = x - w / 2.0 }
    else if align == "right" { dx = x - w }
    ctx.saveGState()
    ctx.textMatrix = .identity
    ctx.textPosition = CGPoint(x: dx, y: CGFloat(H) - yTop - asc)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}
func drawDotGrid(_ ctx: CGContext, color: CGColor, spacing: CGFloat = 46.0, radius: CGFloat = 1.4) {
    ctx.saveGState(); ctx.setFillColor(color)
    var x: CGFloat = spacing / 2
    while x < CGFloat(W) {
        var y: CGFloat = spacing / 2
        while y < CGFloat(H) {
            ctx.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            y += spacing
        }
        x += spacing
    }
    ctx.restoreGState()
}

var imageCache: [String: CGImage] = [:]
func getImage(_ path: String) -> CGImage {
    if let cached = imageCache[path] { return cached }
    let expanded = (path as NSString).expandingTildeInPath
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: expanded) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fatalError("Cannot load image: \(expanded)")
    }
    imageCache[path] = img
    return img
}

func drawImageFit(_ ctx: CGContext, _ img: CGImage, x: CGFloat, yTop: CGFloat, w: CGFloat, h: CGFloat, zoom: CGFloat = 1.0, panX: CGFloat = 0.0, radius: CGFloat = 14.0, alpha: CGFloat = 1.0) {
    let iw = CGFloat(img.width), ih = CGFloat(img.height)
    let sc = min(w / iw, h / ih) * zoom
    let dw = iw * sc, dh = ih * sc
    let dx = x + (w - dw) / 2.0 + panX
    let dy = yTop + (h - dh) / 2.0
    let clip = CGPath(roundedRect: cgRect(x, yTop, w, h), cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.addPath(clip); ctx.clip()
    ctx.setAlpha(alpha); ctx.interpolationQuality = .high
    ctx.draw(img, in: cgRect(dx, dy, dw, dh))
    ctx.restoreGState()
}

// MARK: - Motion Graphics Primitives (Camera, Spotlight, Hand-Drawn Circle, Callout, Cursor)
func cgPt(_ x: CGFloat, _ yTop: CGFloat) -> CGPoint {
    CGPoint(x: x, y: CGFloat(H) - yTop)
}

func resolveColor(_ name: String?, defaultRGB: RGB, theme: Theme) -> RGB {
    switch name ?? "" {
    case "accent": return theme.accent
    case "warn":   return theme.warn
    case "soft":   return theme.accentSoft
    case "white":  return cWhite
    default:       return defaultRGB
    }
}

struct ImageViewport {
    let frameX: CGFloat, frameY: CGFloat, frameW: CGFloat, frameH: CGFloat
    let imgX: CGFloat, imgY: CGFloat, imgW: CGFloat, imgH: CGFloat

    func pt(_ nx: Double, _ ny: Double) -> (CGFloat, CGFloat) {
        (imgX + CGFloat(nx) * imgW, imgY + CGFloat(ny) * imgH)
    }
    func rect(_ r: [Double]) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
        guard r.count >= 4 else { return (imgX, imgY, 0, 0) }
        return (imgX + CGFloat(r[0]) * imgW, imgY + CGFloat(r[1]) * imgH, CGFloat(r[2]) * imgW, CGFloat(r[3]) * imgH)
    }
}

func sampleCamera(_ keyframes: [CameraKeyframe], lt: Double) -> (scale: Double, fx: Double, fy: Double) {
    guard !keyframes.isEmpty else { return (1.0, 0.5, 0.5) }
    if lt <= keyframes[0].t || keyframes.count == 1 {
        let f = keyframes[0].focus
        return (keyframes[0].scale, f.count >= 1 ? f[0] : 0.5, f.count >= 2 ? f[1] : 0.5)
    }
    for i in 0..<(keyframes.count - 1) {
        let k0 = keyframes[i], k1 = keyframes[i + 1]
        if lt >= k0.t && lt <= k1.t {
            let span = max(1e-4, k1.t - k0.t)
            let raw = clamp01((lt - k0.t) / span)
            let p: Double
            switch k1.ease ?? "cubic" {
            case "spring": p = easeSpring(raw * 1.15, stiffness: 150.0, damping: 22.0)
            case "linear": p = raw
            default:       p = easeInOutCubic(raw)
            }
            let f0x = k0.focus.count >= 1 ? k0.focus[0] : 0.5
            let f0y = k0.focus.count >= 2 ? k0.focus[1] : 0.5
            let f1x = k1.focus.count >= 1 ? k1.focus[0] : 0.5
            let f1y = k1.focus.count >= 2 ? k1.focus[1] : 0.5
            return (
                k0.scale + (k1.scale - k0.scale) * p,
                f0x + (f1x - f0x) * p,
                f0y + (f1y - f0y) * p
            )
        }
    }
    let last = keyframes.last!
    let f = last.focus
    return (last.scale, f.count >= 1 ? f[0] : 0.5, f.count >= 2 ? f[1] : 0.5)
}

func computeViewport(img: CGImage, frameX: CGFloat, frameY: CGFloat, frameW: CGFloat, frameH: CGFloat, scale: Double, focusX: Double, focusY: Double) -> ImageViewport {
    let iw = CGFloat(img.width), ih = CGFloat(img.height)
    let baseScale = min(frameW / iw, frameH / ih)
    let zw = iw * baseScale * CGFloat(scale)
    let zh = ih * baseScale * CGFloat(scale)
    var zx = (frameX + frameW / 2.0) - CGFloat(focusX) * zw
    var zy = (frameY + frameH / 2.0) - CGFloat(focusY) * zh
    if zw >= frameW {
        zx = min(frameX, max(frameX + frameW - zw, zx))
    } else {
        zx = frameX + (frameW - zw) / 2.0
    }
    if zh >= frameH {
        zy = min(frameY, max(frameY + frameH - zh, zy))
    } else {
        zy = frameY + (frameH - zh) / 2.0
    }
    return ImageViewport(frameX: frameX, frameY: frameY, frameW: frameW, frameH: frameH, imgX: zx, imgY: zy, imgW: zw, imgH: zh)
}

func drawSpotlight(_ ctx: CGContext, vp: ImageViewport, ann: AnnotationSpec, lt: Double, sceneAlpha: CGFloat, theme: Theme) {
    guard let r = ann.rect, r.count >= 4, lt >= ann.start, lt <= ann.end else { return }
    let fadeIn  = smoothstep(ann.start, ann.start + 0.30, lt)
    let fadeOut = 1.0 - smoothstep(ann.end - 0.25, ann.end, lt)
    let a = CGFloat(min(fadeIn, fadeOut)) * sceneAlpha
    if a <= 0.01 { return }

    let (rx, ry, rw, rh) = vp.rect(r)
    let pad: CGFloat = 6.0
    let cutout = cgRect(rx - pad, ry - pad, rw + pad * 2, rh + pad * 2)
    let outer = cgRect(vp.frameX, vp.frameY, vp.frameW, vp.frameH)
    let maskPath = CGMutablePath()
    maskPath.addRect(outer)
    maskPath.addRoundedRect(in: cutout, cornerWidth: 12, cornerHeight: 12)

    ctx.saveGState()
    ctx.addPath(maskPath)
    ctx.setFillColor(CGColor(gray: 0.02, alpha: CGFloat(ann.dim ?? 0.44) * a))
    ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()

    let col = resolveColor(ann.color, defaultRGB: theme.accent, theme: theme)
    let borderPath = CGPath(roundedRect: cutout, cornerWidth: 12, cornerHeight: 12, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 18, color: col.color(0.55 * a))
    ctx.addPath(borderPath)
    ctx.setStrokeColor(col.color(0.95 * a))
    ctx.setLineWidth(3.0)
    ctx.strokePath()
    ctx.restoreGState()
}

func drawHandCircle(_ ctx: CGContext, vp: ImageViewport, ann: AnnotationSpec, lt: Double, sceneAlpha: CGFloat, theme: Theme) {
    guard let r = ann.rect, r.count >= 4, lt >= ann.start, lt <= ann.end else { return }
    let drawP = easeOutCubic((lt - ann.start) / 0.48)
    let fadeOut = 1.0 - smoothstep(ann.end - 0.25, ann.end, lt)
    let a = CGFloat(fadeOut) * sceneAlpha
    if drawP <= 0.01 || a <= 0.01 { return }

    let (rx, ry, rw, rh) = vp.rect(r)
    let cx = rx + rw / 2.0, cy = ry + rh / 2.0
    let radX = max(24.0, rw * 0.56), radY = max(18.0, rh * 0.62)
    let steps = 72
    let totalAngle = Double.pi * 2.10
    let startAngle = -0.35
    let exactCount = drawP * Double(steps)
    let fullSteps = Int(floor(exactCount))
    let frac = exactCount - Double(fullSteps)

    func ellipsePt(_ idxF: Double) -> CGPoint {
        let th = startAngle + (idxF / Double(steps)) * totalAngle
        let wobble = 1.0 + 0.032 * sin(th * 3.0 + 0.5) + 0.018 * cos(th * 2.0)
        let px = cx + radX * CGFloat(cos(th) * wobble)
        let py = cy + radY * CGFloat(sin(th) * wobble)
        return cgPt(px, py)
    }

    let path = CGMutablePath()
    path.move(to: ellipsePt(0))
    if fullSteps > 0 {
        for i in 1...min(steps, fullSteps) {
            path.addLine(to: ellipsePt(Double(i)))
        }
    }
    if fullSteps < steps && frac > 0.001 {
        path.addLine(to: ellipsePt(Double(fullSteps) + frac))
    }

    let col = resolveColor(ann.color, defaultRGB: theme.warn, theme: theme)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: col.color(0.35 * a))
    ctx.addPath(path)
    ctx.setStrokeColor(col.color(0.95 * a))
    ctx.setLineWidth(4.5)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.restoreGState()
}

func drawHighlightBox(_ ctx: CGContext, vp: ImageViewport, ann: AnnotationSpec, lt: Double, sceneAlpha: CGFloat, theme: Theme) {
    guard let r = ann.rect, r.count >= 4, lt >= ann.start, lt <= ann.end else { return }
    let pop = easeSpring((lt - ann.start) * 1.4, stiffness: 210, damping: 20)
    let fadeOut = 1.0 - smoothstep(ann.end - 0.25, ann.end, lt)
    let a = CGFloat(min(clamp01(pop), fadeOut)) * sceneAlpha
    if a <= 0.01 { return }

    let (rx, ry, rw, rh) = vp.rect(r)
    let col = resolveColor(ann.color, defaultRGB: theme.accent, theme: theme)
    let scale = CGFloat(0.94 + 0.06 * pop)
    let sw = rw * scale, sh = rh * scale
    let sx = rx + (rw - sw) / 2.0, sy = ry + (rh - sh) / 2.0
    drawRoundedRect(ctx, sx, sy, sw, sh, radius: 10, fill: col.color(0.10 * a), stroke: col.color(0.92 * a), lineWidth: 3.2)
}

func drawArrowAnnotation(_ ctx: CGContext, vp: ImageViewport, ann: AnnotationSpec, lt: Double, sceneAlpha: CGFloat, theme: Theme) {
    guard let f = ann.from, let to = ann.to, f.count >= 2, to.count >= 2, lt >= ann.start, lt <= ann.end else { return }
    let drawP = easeOutCubic((lt - ann.start) / 0.40)
    let fadeOut = 1.0 - smoothstep(ann.end - 0.25, ann.end, lt)
    let a = CGFloat(fadeOut) * sceneAlpha
    if drawP <= 0.01 || a <= 0.01 { return }

    let (x0, y0) = vp.pt(f[0], f[1])
    let (x2, y2) = vp.pt(to[0], to[1])
    let mx = (x0 + x2) / 2.0, my = (y0 + y2) / 2.0
    let dx = x2 - x0, dy = y2 - y0
    let cx = mx - dy * 0.16, cy = my + dx * 0.16

    func quadPt(_ u: CGFloat) -> (CGFloat, CGFloat) {
        let inv = 1.0 - u
        return (inv * inv * x0 + 2 * inv * u * cx + u * u * x2,
                inv * inv * y0 + 2 * inv * u * cy + u * u * y2)
    }

    let steps = 32
    let path = CGMutablePath()
    let p0 = quadPt(0)
    path.move(to: cgPt(p0.0, p0.1))
    for i in 1...steps {
        let u = CGFloat(Double(i) / Double(steps) * drawP)
        let p = quadPt(u)
        path.addLine(to: cgPt(p.0, p.1))
    }

    let col = resolveColor(ann.color, defaultRGB: theme.warn, theme: theme)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 8, color: col.color(0.35 * a))
    ctx.addPath(path)
    ctx.setStrokeColor(col.color(0.95 * a))
    ctx.setLineWidth(4.0)
    ctx.setLineCap(.round)
    ctx.strokePath()

    if drawP > 0.72 {
        let headA = CGFloat((drawP - 0.72) / 0.28) * a
        let tip = quadPt(CGFloat(drawP))
        let prev = quadPt(max(0.0, CGFloat(drawP) - 0.06))
        let ang = atan2(tip.1 - prev.1, tip.0 - prev.0)
        let hl: CGFloat = 18.0
        let h1x = tip.0 - hl * cos(ang - 0.48), h1y = tip.1 - hl * sin(ang - 0.48)
        let h2x = tip.0 - hl * cos(ang + 0.48), h2y = tip.1 - hl * sin(ang + 0.48)
        let hp = CGMutablePath()
        hp.move(to: cgPt(h1x, h1y))
        hp.addLine(to: cgPt(tip.0, tip.1))
        hp.addLine(to: cgPt(h2x, h2y))
        ctx.addPath(hp)
        ctx.setStrokeColor(col.color(0.95 * headA))
        ctx.setLineWidth(4.0)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
    }
    ctx.restoreGState()
}

func drawCalloutAnnotation(_ ctx: CGContext, vp: ImageViewport, ann: AnnotationSpec, lt: Double, sceneAlpha: CGFloat, theme: Theme) {
    guard let txt = ann.text, lt >= ann.start, lt <= ann.end else { return }
    let pop = easeSpring((lt - ann.start) * 1.45, stiffness: 220, damping: 20)
    let fadeOut = 1.0 - smoothstep(ann.end - 0.25, ann.end, lt)
    let a = CGFloat(min(clamp01(pop), fadeOut)) * sceneAlpha
    if a <= 0.01 { return }

    let ax: CGFloat, ay: CGFloat
    if let anc = ann.anchor, anc.count >= 2 {
        (ax, ay) = vp.pt(anc[0], anc[1])
    } else if let r = ann.rect, r.count >= 4 {
        let (rx, ry, rw, _) = vp.rect(r)
        ax = rx + rw / 2.0; ay = ry
    } else {
        return
    }

    let font = makeFont("PingFangSC-Semibold", size: 22, weight: .semibold)
    let tw = measureText(txt, font: font).width
    let pw = tw + 42, ph: CGFloat = 46
    let gap: CGFloat = 28
    var px: CGFloat = ax - pw / 2.0
    var py: CGFloat = ay - gap - ph
    let side = ann.side ?? "top"
    if side == "bottom" { py = ay + gap }
    else if side == "left" { px = ax - gap - pw; py = ay - ph / 2.0 }
    else if side == "right" { px = ax + gap; py = ay - ph / 2.0 }

    px = max(vp.frameX + 16, min(vp.frameX + vp.frameW - pw - 16, px))
    py = max(vp.frameY + 14, min(vp.frameY + vp.frameH - ph - 14, py))
    let liftY: CGFloat = CGFloat((1.0 - pop) * 12.0)
    py += (side == "bottom" ? -liftY : liftY)

    let col = resolveColor(ann.color, defaultRGB: theme.accent, theme: theme)
    let lineEndX = max(px + 18, min(px + pw - 18, ax))
    let lineEndY = (py + ph < ay) ? (py + ph) : ((py > ay) ? py : (py + ph / 2.0))
    ctx.saveGState()
    ctx.setStrokeColor(col.color(0.90 * a))
    ctx.setLineWidth(2.4)
    ctx.move(to: cgPt(ax, ay))
    ctx.addLine(to: cgPt(lineEndX, lineEndY))
    ctx.strokePath()
    ctx.setFillColor(col.color(0.28 * a))
    ctx.fillEllipse(in: cgRect(ax - 9, ay - 9, 18, 18))
    ctx.setFillColor(col.color(1.0 * a))
    ctx.fillEllipse(in: cgRect(ax - 4.5, ay - 4.5, 9, 9))
    ctx.restoreGState()

    drawRoundedRect(ctx, px, py, pw, ph, radius: 23,
                    fill: theme.bgDark.color(0.94 * a),
                    stroke: col.color(0.90 * a), lineWidth: 2.0,
                    shadowAlpha: 0.28 * a, shadowBlur: 18, shadowY: -6)
    drawText(ctx, txt, x: px + pw / 2.0, yTop: py + 9, font: font, color: cWhite.ns(1.0), align: "center", alpha: a)
}

func drawAnimatedCursor(_ ctx: CGContext, vp: ImageViewport, keyframes: [CursorKeyframe], lt: Double, sceneAlpha: CGFloat, theme: Theme) {
    guard !keyframes.isEmpty, lt >= keyframes[0].t else { return }
    var nx = keyframes[0].pos[0], ny = keyframes[0].pos[1]
    var hidden = keyframes[0].hide ?? false

    if keyframes.count > 1 {
        if lt >= keyframes.last!.t {
            nx = keyframes.last!.pos[0]; ny = keyframes.last!.pos[1]
            hidden = keyframes.last!.hide ?? false
        } else {
            for i in 0..<(keyframes.count - 1) {
                let k0 = keyframes[i], k1 = keyframes[i + 1]
                if lt >= k0.t && lt <= k1.t {
                    hidden = k0.hide ?? false
                    let span = max(1e-4, k1.t - k0.t)
                    let u = easeInOutCubic((lt - k0.t) / span)
                    let x0 = k0.pos[0], y0 = k0.pos[1], x1 = k1.pos[0], y1 = k1.pos[1]
                    let dx = x1 - x0, dy = y1 - y0
                    let cx = (x0 + x1) * 0.5 - dy * 0.10
                    let cy = (y0 + y1) * 0.5 + dx * 0.10
                    let inv = 1.0 - u
                    nx = inv * inv * x0 + 2 * inv * u * cx + u * u * x1
                    ny = inv * inv * y0 + 2 * inv * u * cy + u * u * y1
                    break
                }
            }
        }
    }
    if hidden { return }
    let fadeIn = smoothstep(keyframes[0].t, keyframes[0].t + 0.18, lt)
    let a = CGFloat(fadeIn) * sceneAlpha
    if a <= 0.01 { return }

    let (px, py) = vp.pt(nx, ny)
    var pressScale: CGFloat = 1.0

    for k in keyframes where (k.click ?? false) {
        let dt = lt - k.t
        if dt >= 0.0 && dt <= 0.50 {
            let rp = easeOutCubic(dt / 0.48)
            let ra = CGFloat(1.0 - rp) * a
            let (rx, ry) = vp.pt(k.pos[0], k.pos[1])
            let r1 = CGFloat(10.0 + rp * 44.0)
            let r2 = CGFloat(6.0 + rp * 26.0)
            ctx.saveGState()
            ctx.setStrokeColor(theme.accent.color(0.90 * ra))
            ctx.setLineWidth(3.0)
            ctx.strokeEllipse(in: cgRect(rx - r1, ry - r1, r1 * 2, r1 * 2))
            ctx.setFillColor(theme.accent.color(0.24 * ra))
            ctx.fillEllipse(in: cgRect(rx - r2, ry - r2, r2 * 2, r2 * 2))
            ctx.restoreGState()

            if dt < 0.18 {
                let cp = sin((dt / 0.18) * Double.pi)
                pressScale = CGFloat(1.0 - 0.18 * cp)
            }
        }
    }

    let s: CGFloat = 1.45 * pressScale
    let pts: [(CGFloat, CGFloat)] = [
        (0, 0), (0, 22), (5.2, 17.2), (8.8, 25.0), (12.0, 23.5), (8.4, 15.8), (15.2, 15.8)
    ]
    let path = CGMutablePath()
    path.move(to: cgPt(px + pts[0].0 * s, py + pts[0].1 * s))
    for p in pts.dropFirst() {
        path.addLine(to: cgPt(px + p.0 * s, py + p.1 * s))
    }
    path.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 2, height: -4), blur: 8, color: CGColor(gray: 0.0, alpha: 0.36 * a))
    ctx.addPath(path)
    ctx.setFillColor(CGColor(gray: 0.06, alpha: a))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(gray: 1.0, alpha: a))
    ctx.setLineWidth(2.4)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.restoreGState()
}

// MARK: - Fonts
let fTitleLg   = makeFont("PingFangSC-Semibold", size: 70, weight: .semibold)
let fTitleMd   = makeFont("PingFangSC-Semibold", size: 54, weight: .semibold)
let fSub       = makeFont("PingFangSC-Regular", size: 31, weight: .regular)
let fCardT     = makeFont("PingFangSC-Semibold", size: 28, weight: .semibold)
let fCardB     = makeFont("PingFangSC-Regular", size: 22, weight: .regular)
let fBadge     = makeFont("PingFangSC-Medium", size: 20, weight: .medium)
let fMono      = makeFont("Menlo-Bold", size: 18, weight: .bold)
let fMetricN   = makeFont("SFProDisplay-Bold", size: 84, weight: .bold)
let fMetricU   = makeFont("PingFangSC-Semibold", size: 30, weight: .semibold)
let fSubBar    = makeFont("PingFangSC-Medium", size: 31, weight: .medium)
let fUrlPill   = makeFont("Menlo-Bold", size: 34, weight: .bold)
let cWhite     = RGB(r: 0.985, g: 0.985, b: 0.975)

// MARK: - Load CLI Args
guard CommandLine.arguments.count >= 5 else {
    print("Usage: promo_engine <storyboard.json> <subtitles.json> <bgm.wav> <out.mp4> [--no-burn-subs] [--2k|--4k]")
    exit(1)
}
let sbPath   = CommandLine.arguments[1]
let subPath  = CommandLine.arguments[2]
let bgmPath  = CommandLine.arguments[3]
let outPath  = CommandLine.arguments[4]
let burnSubs = !CommandLine.arguments.contains("--no-burn-subs")
let is4K     = CommandLine.arguments.contains("--4k")
let is2K     = !is4K && CommandLine.arguments.contains("--2k")
let outW     = is4K ? 3840 : (is2K ? 2560 : W)
let outH     = is4K ? 2160 : (is2K ? 1440 : H)
let outScale: CGFloat = CGFloat(outW) / CGFloat(W)

let sb = try JSONDecoder().decode(Storyboard.self, from: Data(contentsOf: URL(fileURLWithPath: sbPath)))
let cues: [SubtitleCue] = {
    if subPath == "/dev/null" || !FileManager.default.fileExists(atPath: subPath) { return [] }
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: subPath)), !data.isEmpty else { return [] }
    return (try? JSONDecoder().decode(SubtitleFile.self, from: data).cues) ?? []
}()
let theme = resolveTheme(sb.theme)
let isDarkTheme = (sb.theme == "studio_dark")
let isCinema = (sb.style == "cinema")
let totalFrames = Int(round(sb.duration_sec * Double(FPS)))

// Preload all referenced images
for sc in sb.scenes {
    if let p = sc.image { _ = getImage(p) }
    if let p2 = sc.image2 { _ = getImage(p2) }
}

func drawAmbientStageBg(_ ctx: CGContext, dark: Bool) {
    let cs = CGColorSpaceCreateDeviceRGB()
    let baseTop = dark ? RGB(r: 0.035, g: 0.048, b: 0.075) : theme.bgLight
    let baseBot = dark ? RGB(r: 0.062, g: 0.082, b: 0.125) : RGB(r: max(0.0, theme.bgLight.r - 0.035), g: max(0.0, theme.bgLight.g - 0.032), b: max(0.0, theme.bgLight.b - 0.015))
    if let grad = CGGradient(colorsSpace: cs, colors: [baseTop.color(1.0), baseBot.color(1.0)] as CFArray, locations: [0.0, 1.0]) {
        ctx.saveGState()
        ctx.drawLinearGradient(grad, start: cgPt(0, 0), end: cgPt(CGFloat(W), CGFloat(H)), options: [])
        ctx.restoreGState()
    }
    // Soft radial ambient glows (Screen Studio / Apple stage feel)
    let glow1 = dark ? theme.accent.color(0.16) : theme.accent.color(0.09)
    let glow2 = dark ? theme.accentSoft.color(0.10) : theme.warn.color(0.06)
    let clear = CGColor(colorSpace: cs, components: [0, 0, 0, 0])!
    if let g1 = CGGradient(colorsSpace: cs, colors: [glow1, clear] as CFArray, locations: [0.0, 1.0]) {
        ctx.saveGState()
        ctx.drawRadialGradient(g1, startCenter: cgPt(CGFloat(W) * 0.82, CGFloat(H) * 0.14), startRadius: 0,
                               endCenter: cgPt(CGFloat(W) * 0.82, CGFloat(H) * 0.14), endRadius: 820, options: [])
        ctx.restoreGState()
    }
    if let g2 = CGGradient(colorsSpace: cs, colors: [glow2, clear] as CFArray, locations: [0.0, 1.0]) {
        ctx.saveGState()
        ctx.drawRadialGradient(g2, startCenter: cgPt(CGFloat(W) * 0.16, CGFloat(H) * 0.86), startRadius: 0,
                               endCenter: cgPt(CGFloat(W) * 0.16, CGFloat(H) * 0.86), endRadius: 760, options: [])
        ctx.restoreGState()
    }
}

func drawEphemeralCornerTag(_ ctx: CGContext, sc: SceneSpec, lt: Double, sceneAlpha: CGFloat) {
    guard let label = sc.headline ?? sc.chapter, !label.isEmpty else { return }
    let fadeIn  = smoothstep(0.18, 0.52, lt)
    let fadeOut = 1.0 - smoothstep(2.45, 2.95, lt)
    let a = CGFloat(min(fadeIn, fadeOut)) * sceneAlpha
    if a <= 0.01 { return }
    let font = makeFont("PingFangSC-Medium", size: 22, weight: .medium)
    let tw = measureText(label, font: font).width
    let pw = tw + 56, ph: CGFloat = 44
    let px: CGFloat = 92, py: CGFloat = 62 - CGFloat((1.0 - fadeIn) * 10.0)
    drawRoundedRect(ctx, px, py, pw, ph, radius: 22,
                    fill: RGB(r: 0.06, g: 0.08, b: 0.12).color(0.82 * a),
                    stroke: cWhite.color(0.20 * a), lineWidth: 1.2,
                    shadowAlpha: 0.25 * a, shadowBlur: 18, shadowY: -6)
    ctx.saveGState()
    ctx.setFillColor(theme.accentSoft.color(0.95 * a))
    ctx.fillEllipse(in: cgRect(px + 18, py + 17, 10, 10))
    ctx.restoreGState()
    drawText(ctx, label, x: px + 38, yTop: py + 8, font: font, color: cWhite.ns(0.96), alpha: a)
}

func drawTopBar(_ ctx: CGContext, t: Double, idx: Int, total: Int, dark: Bool) {
    if isCinema { return }
    let prog = CGFloat(clamp01(t / sb.duration_sec)) * CGFloat(W)
    fillRect(ctx, 0, 0, CGFloat(W), 5, dark ? cWhite.color(0.12) : theme.borderLight.color(0.7))
    fillRect(ctx, 0, 0, prog, 5, dark ? theme.accentSoft.color(0.95) : theme.accent.color(1.0))

    drawText(ctx, sb.brand_wordmark, x: 72, yTop: 30, font: fMono, color: dark ? theme.accentSoft.ns(0.88) : theme.muted.ns(0.92))
    let lbl = String(format: "%02d / %02d", idx, total)
    drawRoundedRect(ctx, CGFloat(W) - 178, 22, 106, 36, radius: 18,
                    fill: dark ? cWhite.color(0.10) : theme.accentTint.color(1.0),
                    stroke: dark ? theme.accentSoft.color(0.28) : theme.accent.color(0.25), lineWidth: 1.2)
    drawText(ctx, lbl, x: CGFloat(W) - 125, yTop: 29, font: fMono, color: dark ? cWhite.ns(0.92) : theme.accent.ns(1.0), align: "center")
}

func renderScene(_ ctx: CGContext, sc: SceneSpec, idx: Int, t: Double) {
    let lt = (idx == 0) ? (t - sc.start + 0.45) : (t - sc.start)
    let dur = max(0.5, sc.end - sc.start)
    let dark = sc.dark ?? isDarkTheme
    let bg = dark ? theme.bgDark : theme.bgLight
    let textMain = dark ? cWhite : theme.ink
    let textSub  = dark ? cWhite : theme.muted

    if isCinema {
        drawAmbientStageBg(ctx, dark: dark)
    } else {
        fillRect(ctx, 0, 0, CGFloat(W), CGFloat(H), bg.color())
        drawDotGrid(ctx, color: dark ? cWhite.color(0.05) : theme.accent.color(0.045))
    }

    switch sc.kind {
    case "kinetic_hook":
        let p1 = easeOutCubic(lt / 0.55)
        let p2 = easeOutCubic((lt - 0.35) / 0.55)
        let p3 = easeOutCubic((lt - 0.70) / 0.50)
        let exitP = 1.0 - smoothstep(dur - 0.30, dur, lt)
        let a1 = CGFloat(min(p1, exitP)), a2 = CGFloat(min(p2, exitP)), a3 = CGFloat(min(p3, exitP))
        let fHero = makeFont("PingFangSC-Semibold", size: 78, weight: .semibold)
        if let eye = sc.eyebrow {
            drawText(ctx, eye, x: CGFloat(W) / 2, yTop: 318 + CGFloat((1.0 - p1) * 16), font: fMono, color: (dark ? theme.accentSoft : theme.accent).ns(0.85), align: "center", alpha: a1)
        }
        if let h1 = sc.headline {
            drawText(ctx, h1, x: CGFloat(W) / 2, yTop: 374 + CGFloat((1.0 - p1) * 26), font: fHero, color: textMain.ns(0.98), align: "center", alpha: a1)
        }
        if let h2 = sc.headline2 {
            drawText(ctx, h2, x: CGFloat(W) / 2, yTop: 484 + CGFloat((1.0 - p2) * 26), font: fHero, color: (dark ? theme.accentSoft : theme.accent).ns(1.0), align: "center", alpha: a2)
        }
        if let sub = sc.subtitle {
            drawText(ctx, sub, x: CGFloat(W) / 2, yTop: 616 + CGFloat((1.0 - p3) * 18), font: fSub, color: textSub.ns(dark ? 0.76 : 0.90), align: "center", alpha: a3)
        }
    case "hook_cards":
        let p1 = easeOutCubic(lt / 0.65)
        let p2 = easeOutCubic((lt - 0.65) / 0.65)
        if let eye = sc.eyebrow {
            let ew = measureText(eye, font: fBadge).width + 52
            let ey: CGFloat = 186 + CGFloat((1.0 - p1) * 20)
            drawRoundedRect(ctx, (CGFloat(W) - ew) / 2, ey, ew, 42, radius: 21, fill: theme.warn.color(0.16 * p1), stroke: theme.warn.color(0.55 * p1), lineWidth: 1.5)
            drawText(ctx, eye, x: CGFloat(W) / 2, yTop: ey + 8, font: fBadge, color: theme.warn.ns(1.0), align: "center", alpha: CGFloat(p1))
        }
        if let h1 = sc.headline {
            drawText(ctx, h1, x: CGFloat(W) / 2, yTop: 268 + CGFloat((1.0 - p1) * 24), font: fTitleLg, color: textMain.ns(0.96), align: "center", alpha: CGFloat(p1))
        }
        if let h2 = sc.headline2 {
            drawText(ctx, h2, x: CGFloat(W) / 2, yTop: 364 + CGFloat((1.0 - p2) * 24), font: fTitleLg, color: (dark ? theme.accentSoft : theme.accent).ns(1.0), align: "center", alpha: CGFloat(p2))
        }
        if let cards = sc.cards, !cards.isEmpty {
            let n = cards.count
            let gap: CGFloat = 26
            let cw: CGFloat = (CGFloat(W) - 180 - gap * CGFloat(n - 1)) / CGFloat(n)
            let ch: CGFloat = 158
            let sx: CGFloat = 90
            for (ci, c) in cards.enumerated() {
                let cp = easeSpring(lt - (1.2 + Double(ci) * 0.28))
                if cp <= 0.01 { continue }
                let cx = sx + CGFloat(ci) * (cw + gap)
                let cy: CGFloat = 548 + CGFloat((1.0 - cp) * 36)
                drawRoundedRect(ctx, cx, cy, cw, ch, radius: 18,
                                fill: dark ? theme.bgDarkCard.color(0.92 * cp) : theme.cardLight.color(CGFloat(cp)),
                                stroke: dark ? theme.warn.color(0.42 * cp) : theme.borderLight.color(CGFloat(cp)), lineWidth: 1.5, shadowAlpha: dark ? 0.22 * CGFloat(cp) : 0.08 * CGFloat(cp))
                ctx.saveGState(); ctx.setFillColor(theme.warn.color(CGFloat(cp)))
                ctx.fillEllipse(in: cgRect(cx + 24, cy + 34, 12, 12)); ctx.restoreGState()
                drawText(ctx, c.title, x: cx + 48, yTop: cy + 22, font: fCardT, color: textMain.ns(1.0), alpha: CGFloat(cp))
                drawText(ctx, c.desc, x: cx + 24, yTop: cy + 84, font: fCardB, color: textSub.ns(dark ? 0.72 : 1.0), alpha: CGFloat(cp))
            }
        }

    case "hero_split":
        let p = easeOutCubic(lt / 0.75)
        let tp = easeOutCubic((lt - 0.25) / 0.75)
        if let imgPath = sc.image {
            let img = getImage(imgPath)
            let fy: CGFloat = 148 + CGFloat(sin(lt * 1.5) * 4.5)
            let fx: CGFloat = 110 - CGFloat((1.0 - p) * 60)
            let fw: CGFloat = 620, fh: CGFloat = 710
            drawRoundedRect(ctx, fx, fy, fw, fh, radius: 20, fill: (dark ? theme.bgDarkCard : theme.cardLight).color(CGFloat(p)), stroke: theme.borderLight.color(CGFloat(p)), lineWidth: 1.5, shadowAlpha: 0.16 * CGFloat(p), shadowBlur: 32, shadowY: -14)
            drawImageFit(ctx, img, x: fx + 12, yTop: fy + 12, w: fw - 24, h: fh - 24, radius: 14, alpha: CGFloat(p))
        }
        let rx: CGFloat = 790 + CGFloat((1.0 - tp) * 36)
        if let eye = sc.eyebrow {
            let ew = measureText(eye, font: fBadge).width + 44
            drawRoundedRect(ctx, rx, 158, ew, 40, radius: 20, fill: theme.accentTint.color(CGFloat(tp)), stroke: theme.accent.color(0.35 * tp), lineWidth: 1.2)
            drawText(ctx, eye, x: rx + ew / 2, yTop: 165, font: fBadge, color: (dark ? theme.accentSoft : theme.accent).ns(1.0), align: "center", alpha: CGFloat(tp))
        }
        if let h1 = sc.headline {
            drawText(ctx, h1, x: rx, yTop: 224, font: fTitleLg, color: textMain.ns(1.0), alpha: CGFloat(tp))
        }
        if let sub = sc.subtitle {
            drawText(ctx, sub, x: rx, yTop: 332, font: fSub, color: textSub.ns(dark ? 0.80 : 1.0), alpha: CGFloat(tp))
        }
        fillRect(ctx, rx, 396, 84 * CGFloat(tp), 5, theme.accent.color(CGFloat(tp)))
        if let cards = sc.cards {
            let pw: CGFloat = 490, ph: CGFloat = 122
            for (ci, c) in cards.prefix(4).enumerated() {
                let col = ci % 2, row = ci / 2
                let cp = easeSpring(lt - (0.65 + Double(ci) * 0.22))
                if cp <= 0.01 { continue }
                let px = rx + CGFloat(col) * (pw + 22)
                let py: CGFloat = 446 + CGFloat(row) * (ph + 22) + CGFloat((1.0 - cp) * 24)
                drawRoundedRect(ctx, px, py, pw, ph, radius: 16, fill: (dark ? theme.bgDarkCard : theme.cardLight).color(CGFloat(cp)), stroke: theme.borderLight.color(CGFloat(cp)), lineWidth: 1.4, shadowAlpha: 0.07 * CGFloat(cp), shadowBlur: 16, shadowY: -6)
                drawText(ctx, c.title, x: px + 24, yTop: py + 22, font: fCardT, color: (dark ? theme.accentSoft : theme.accent).ns(1.0), alpha: CGFloat(cp))
                drawText(ctx, c.desc, x: px + 24, yTop: py + 68, font: fCardB, color: textSub.ns(dark ? 0.78 : 1.0), alpha: CGFloat(cp))
            }
        }

    case "screenshot_stage":
        let slide = (sc.transition ?? "paper_slide") == "paper_slide"
        let snap  = (sc.transition ?? "") == "snap_cut"
        let enterP = snap ? easeOutCubic(lt / 0.18) : easeOutCubic(lt / 0.50)
        let exitP = (slide || snap) ? 1.0 : (1.0 - smoothstep(dur - 0.30, dur, lt))
        let alpha = CGFloat(min(enterP, exitP))
        let sxOff: CGFloat = slide ? CGFloat((1.0 - enterP) * 60.0) : 0.0

        let fx: CGFloat, fy: CGFloat, fw: CGFloat, fh: CGFloat
        let inX: CGFloat, inY: CGFloat, inW: CGFloat, inH: CGFloat, cornerR: CGFloat
        if isCinema {
            fx = 64 + sxOff; fy = 36; fw = CGFloat(W) - 128; fh = 960
            inX = fx; inY = fy; inW = fw; inH = fh; cornerR = 20
            drawRoundedRect(ctx, fx, fy, fw, fh, radius: cornerR,
                            fill: (dark ? RGB(r: 0.05, g: 0.07, b: 0.10) : cWhite).color(alpha),
                            stroke: nil, lineWidth: 0,
                            shadowAlpha: dark ? 0.48 * alpha : 0.18 * alpha, shadowBlur: 48, shadowY: -18)
        } else {
            var titleX: CGFloat = 96
            if let ch = sc.chapter {
                let tw = measureText(ch, font: fBadge).width + 44
                drawRoundedRect(ctx, 96, 94, tw, 38, radius: 19, fill: theme.accent.color(alpha))
                drawText(ctx, ch, x: 96 + tw / 2, yTop: 100, font: fBadge, color: cWhite.ns(1.0), align: "center", alpha: alpha)
                titleX = 96 + tw + 20
            }
            if let h1 = sc.headline {
                drawText(ctx, h1, x: titleX, yTop: 92, font: makeFont("PingFangSC-Semibold", size: 33, weight: .semibold), color: textMain.ns(1.0), alpha: alpha)
            }
            if let sub = sc.subtitle {
                drawText(ctx, sub, x: CGFloat(W) - 96, yTop: 100, font: fBadge, color: textSub.ns(dark ? 0.78 : 1.0), align: "right", alpha: alpha)
            }
            fx = 96 + sxOff; fy = 152; fw = CGFloat(W) - 192; fh = 754
            inX = fx + 18; inY = fy + 16; inW = fw - 36; inH = fh - 32; cornerR = 14
            drawRoundedRect(ctx, fx, fy, fw, fh, radius: 22, fill: (dark ? theme.bgDarkCard : theme.cardLight).color(alpha), stroke: theme.borderLight.color(alpha), lineWidth: 1.6, shadowAlpha: dark ? 0.28 * alpha : 0.11 * alpha, shadowBlur: 32, shadowY: -12)
        }
        if let imgPath = sc.image {
            let img = getImage(imgPath)
            let hasDirector = (sc.camera != nil) || (sc.cursor != nil) || (sc.annotations != nil)
            if hasDirector {
                let cam = sampleCamera(sc.camera ?? [], lt: lt)
                let snapBoost = snap ? (0.97 + 0.03 * enterP) : 1.0
                let vp = computeViewport(img: img, frameX: inX, frameY: inY, frameW: inW, frameH: inH, scale: cam.scale * snapBoost, focusX: cam.fx, focusY: cam.fy)
                let clip = CGPath(roundedRect: cgRect(inX, inY, inW, inH), cornerWidth: cornerR, cornerHeight: cornerR, transform: nil)
                ctx.saveGState()
                ctx.addPath(clip); ctx.clip()
                ctx.setAlpha(alpha); ctx.interpolationQuality = .high
                ctx.draw(img, in: cgRect(vp.imgX, vp.imgY, vp.imgW, vp.imgH))
                ctx.setAlpha(1.0)
                if let anns = sc.annotations {
                    for ann in anns where ann.type == "spotlight" { drawSpotlight(ctx, vp: vp, ann: ann, lt: lt, sceneAlpha: alpha, theme: theme) }
                    for ann in anns where ann.type == "box"       { drawHighlightBox(ctx, vp: vp, ann: ann, lt: lt, sceneAlpha: alpha, theme: theme) }
                    for ann in anns where ann.type == "circle"    { drawHandCircle(ctx, vp: vp, ann: ann, lt: lt, sceneAlpha: alpha, theme: theme) }
                    for ann in anns where ann.type == "arrow"     { drawArrowAnnotation(ctx, vp: vp, ann: ann, lt: lt, sceneAlpha: alpha, theme: theme) }
                }
                if let cur = sc.cursor {
                    drawAnimatedCursor(ctx, vp: vp, keyframes: cur, lt: lt, sceneAlpha: alpha, theme: theme)
                }
                ctx.restoreGState()
                if isCinema {
                    drawRoundedRect(ctx, fx, fy, fw, fh, radius: cornerR, fill: nil, stroke: cWhite.color((dark ? 0.16 : 0.72) * alpha), lineWidth: 1.5)
                }
                if let anns = sc.annotations {
                    for ann in anns where ann.type == "callout"   { drawCalloutAnnotation(ctx, vp: vp, ann: ann, lt: lt, sceneAlpha: alpha, theme: theme) }
                }
            } else {
                let zp = clamp01(lt / dur)
                let snapBoost: CGFloat = snap ? CGFloat(0.97 + 0.03 * enterP) : 1.0
                drawImageFit(ctx, img, x: inX, yTop: inY, w: inW, h: inH, zoom: (1.0 + CGFloat(zp) * 0.045) * snapBoost, panX: CGFloat((zp - 0.5) * -14), radius: cornerR, alpha: alpha)
                if isCinema {
                    drawRoundedRect(ctx, fx, fy, fw, fh, radius: cornerR, fill: nil, stroke: cWhite.color((dark ? 0.16 : 0.72) * alpha), lineWidth: 1.5)
                }
            }
        }
        if isCinema {
            drawEphemeralCornerTag(ctx, sc: sc, lt: lt, sceneAlpha: alpha)
        }

    case "dual_device":
        let enterP = easeOutCubic(lt / 0.55)
        let phoneP = easeSpring(lt - 0.30)
        if !isCinema {
            var titleX: CGFloat = 96
            if let ch = sc.chapter {
                let tw = measureText(ch, font: fBadge).width + 44
                drawRoundedRect(ctx, 96, 94, tw, 38, radius: 19, fill: theme.accent.color(CGFloat(enterP)))
                drawText(ctx, ch, x: 96 + tw / 2, yTop: 100, font: fBadge, color: cWhite.ns(1.0), align: "center", alpha: CGFloat(enterP))
                titleX = 96 + tw + 20
            }
            if let h1 = sc.headline {
                drawText(ctx, h1, x: titleX, yTop: 92, font: makeFont("PingFangSC-Semibold", size: 33, weight: .semibold), color: textMain.ns(1.0), alpha: CGFloat(enterP))
            }
            if let sub = sc.subtitle {
                drawText(ctx, sub, x: CGFloat(W) - 96, yTop: 100, font: fBadge, color: textSub.ns(dark ? 0.78 : 1.0), align: "right", alpha: CGFloat(enterP))
            }
        }
        let topY: CGFloat = isCinema ? 56 : 158
        let devH: CGFloat = isCinema ? 912 : 742
        // Left: Mac Desktop Frame
        let mx: CGFloat = (isCinema ? 64 : 96) - CGFloat((1.0 - enterP) * 50), my: CGFloat = topY, mw: CGFloat = isCinema ? 1310 : 1230, mh: CGFloat = devH
        drawRoundedRect(ctx, mx, my, mw, mh, radius: 22, fill: (dark ? theme.bgDarkCard : theme.cardLight).color(CGFloat(enterP)), stroke: isCinema ? cWhite.color((dark ? 0.16 : 0.70) * CGFloat(enterP)) : theme.borderLight.color(CGFloat(enterP)), lineWidth: 1.5, shadowAlpha: dark ? 0.42 * CGFloat(enterP) : 0.16 * CGFloat(enterP), shadowBlur: 40, shadowY: -16)
        if let p1 = sc.image {
            drawImageFit(ctx, getImage(p1), x: mx + (isCinema ? 0 : 14), yTop: my + (isCinema ? 0 : 14), w: mw - (isCinema ? 0 : 28), h: mh - (isCinema ? 0 : 28), zoom: 1.0 + CGFloat(clamp01(lt / dur)) * 0.03, radius: isCinema ? 20 : 14, alpha: CGFloat(enterP))
        }
        // Right: iPhone Floating Device Bezel
        let ix: CGFloat = isCinema ? 1424 : 1410, iy: CGFloat = topY + CGFloat((1.0 - phoneP) * 48) + CGFloat(sin(lt * 1.6) * 4.0)
        let iw: CGFloat = isCinema ? 432 : 396, ih: CGFloat = devH
        drawRoundedRect(ctx, ix, iy, iw, ih, radius: 44, fill: RGB(r: 0.09, g: 0.11, b: 0.14).color(CGFloat(phoneP)), stroke: theme.accentSoft.color(0.45 * phoneP), lineWidth: 2.5, shadowAlpha: 0.34 * CGFloat(phoneP), shadowBlur: 40, shadowY: -16)
        if let p2 = sc.image2 {
            drawImageFit(ctx, getImage(p2), x: ix + 14, yTop: iy + 14, w: iw - 28, h: ih - 28, radius: 32, alpha: CGFloat(phoneP))
        }
        if isCinema {
            drawEphemeralCornerTag(ctx, sc: sc, lt: lt, sceneAlpha: CGFloat(enterP))
        }

    case "metrics_evidence":
        let hp = easeOutCubic(lt / 0.55)
        if let eye = sc.eyebrow {
            let ew = measureText(eye, font: fBadge).width + 48
            drawRoundedRect(ctx, (CGFloat(W) - ew) / 2, 108, ew, 40, radius: 20, fill: theme.accentTint.color(CGFloat(hp)), stroke: theme.accent.color(0.35 * hp), lineWidth: 1.2)
            drawText(ctx, eye, x: CGFloat(W) / 2, yTop: 115, font: fBadge, color: (dark ? theme.accentSoft : theme.accent).ns(1.0), align: "center", alpha: CGFloat(hp))
        }
        if let h1 = sc.headline {
            drawText(ctx, h1, x: CGFloat(W) / 2, yTop: 174, font: fTitleMd, color: textMain.ns(1.0), align: "center", alpha: CGFloat(hp))
        }
        if let metrics = sc.metrics {
            let cw: CGFloat = 536, ch: CGFloat = 388, gap: CGFloat = 38
            let sx = (CGFloat(W) - (cw * 3 + gap * 2)) / 2
            let accents = [theme.accent, theme.warn, theme.accentSoft]
            for (mi, m) in metrics.prefix(3).enumerated() {
                let cp = easeSpring(lt - (0.25 + Double(mi) * 0.25))
                if cp <= 0.01 { continue }
                let cx = sx + CGFloat(mi) * (cw + gap)
                let cy: CGFloat = 286 + CGFloat((1.0 - cp) * 48)
                let acc = accents[mi % accents.count]
                drawRoundedRect(ctx, cx, cy, cw, ch, radius: 24, fill: (dark ? theme.bgDarkCard : theme.cardLight).color(CGFloat(cp)), stroke: theme.borderLight.color(CGFloat(cp)), lineWidth: 1.5, shadowAlpha: 0.10 * CGFloat(cp), shadowBlur: 26, shadowY: -10)
                drawRoundedRect(ctx, cx + 36, cy + 32, 64, 8, radius: 4, fill: acc.color(CGFloat(cp)))
                let val = Int(round(Double(m.target) * easeOutCubic((lt - (0.35 + Double(mi) * 0.25)) / 0.95)))
                let ns = "\(val)"
                let nw = measureText(ns, font: fMetricN).width
                drawText(ctx, ns, x: cx + 36, yTop: cy + 68, font: fMetricN, color: acc.ns(1.0), alpha: CGFloat(cp))
                drawText(ctx, m.unit, x: cx + 44 + nw, yTop: cy + 118, font: fMetricU, color: textSub.ns(dark ? 0.85 : 1.0), alpha: CGFloat(cp))
                drawText(ctx, m.title, x: cx + 36, yTop: cy + 202, font: makeFont("PingFangSC-Semibold", size: 31, weight: .semibold), color: textMain.ns(1.0), alpha: CGFloat(cp))
                for (li, line) in m.desc.components(separatedBy: "\n").enumerated() {
                    drawText(ctx, line, x: cx + 36, yTop: cy + 260 + CGFloat(li) * 36, font: fCardB, color: textSub.ns(dark ? 0.78 : 1.0), alpha: CGFloat(cp))
                }
            }
        }
        if let pills = sc.pills, !pills.isEmpty {
            let rp = easeOutCubic((lt - 1.3) / 0.6)
            if rp > 0.01 {
                let ws = pills.map { measureText($0, font: fMono).width + 38 }
                let totalW = ws.reduce(0, +) + CGFloat(pills.count - 1) * 14
                var cx = (CGFloat(W) - totalW) / 2
                for (pi, p) in pills.enumerated() {
                    let w = ws[pi]
                    let py: CGFloat = 766 + CGFloat((1.0 - rp) * 18)
                    drawRoundedRect(ctx, cx, py, w, 46, radius: 23, fill: (dark ? theme.bgDarkCard : theme.cardLight).color(CGFloat(rp)), stroke: theme.accent.color(0.45 * rp), lineWidth: 1.4)
                    drawText(ctx, p, x: cx + w / 2, yTop: py + 11, font: fMono, color: (dark ? theme.accentSoft : theme.accent).ns(1.0), align: "center", alpha: CGFloat(rp))
                    cx += w + 14
                }
            }
        }

    case "cta_close":
        let p = easeOutCubic(lt / 0.65)
        let ctaP = easeOutCubic((lt - 0.35) / 0.6)
        let hasImg = (sc.image != nil)
        let rx: CGFloat = hasImg ? 720 : CGFloat(W) / 2
        let align = hasImg ? "left" : "center"
        if let imgPath = sc.image {
            let cw: CGFloat = 410, ch: CGFloat = 510
            let cx: CGFloat = 220, cy: CGFloat = 228 + CGFloat((1.0 - p) * 28) + CGFloat(sin(lt * 1.6) * 4)
            drawRoundedRect(ctx, cx, cy, cw, ch, radius: 22, fill: cWhite.color(CGFloat(p)), stroke: theme.accentSoft.color(0.4 * p), lineWidth: 1.5, shadowAlpha: 0.32 * CGFloat(p), shadowBlur: 40, shadowY: -16)
            drawImageFit(ctx, getImage(imgPath), x: cx + 10, yTop: cy + 10, w: cw - 20, h: ch - 20, radius: 14, alpha: CGFloat(p))
        }
        if let h1 = sc.headline {
            drawText(ctx, h1, x: rx, yTop: 266, font: fTitleLg, color: (dark ? cWhite : theme.ink).ns(1.0), align: align, alpha: CGFloat(p))
        }
        if let sub = sc.subtitle {
            drawText(ctx, sub, x: rx, yTop: 374, font: makeFont("PingFangSC-Regular", size: 34, weight: .regular), color: (dark ? theme.accentSoft : theme.accent).ns(0.95), align: align, alpha: CGFloat(p))
        }
        if let url = sc.url {
            let uw = max(480, measureText(url, font: fUrlPill).width + 96)
            let ux = hasImg ? rx : (CGFloat(W) - uw) / 2
            let uy: CGFloat = 478 + CGFloat((1.0 - ctaP) * 22)
            drawRoundedRect(ctx, ux, uy, uw, 84, radius: 42, fill: (dark ? cWhite : theme.accent).color(CGFloat(ctaP)), stroke: theme.accentSoft.color(CGFloat(ctaP)), lineWidth: 2.0, shadowAlpha: 0.28 * CGFloat(ctaP), shadowBlur: 28, shadowY: -10)
            drawText(ctx, url, x: ux + uw / 2, yTop: uy + 21, font: fUrlPill, color: (dark ? theme.bgDark : cWhite).ns(1.0), align: "center", alpha: CGFloat(ctaP))
        }
        if let ft = sc.footer {
            drawText(ctx, ft, x: rx, yTop: 616, font: fSub, color: (dark ? cWhite : theme.muted).ns(0.85), align: align, alpha: CGFloat(ctaP))
        }

    default:
        break
    }

    // InkWipe exit transition if next scene exists
    if sc.transition == "ink_wipe", t >= sc.end - 0.40 {
        let wp = easeInOutCubic((t - (sc.end - 0.40)) / 0.40)
        let wipeColor = dark ? theme.bgLight : theme.bgDark
        fillRect(ctx, 0, 0, CGFloat(W) * CGFloat(wp), CGFloat(H), wipeColor.color())
    }

    drawTopBar(ctx, t: t, idx: idx + 1, total: sb.scenes.count, dark: dark)
}

func drawSubtitle(_ ctx: CGContext, t: Double, dark: Bool) {
    guard burnSubs else { return }
    guard let cue = cues.first(where: { t >= $0.start && t <= $0.end }) else { return }
    let alpha = CGFloat(min(smoothstep(cue.start, cue.start + 0.12, t), 1.0 - smoothstep(cue.end - 0.12, cue.end, t)))
    if alpha <= 0.01 { return }
    if isCinema {
        // Cinema bottom gradient scrim + crisp borderless subtitle (zero clunky pill)
        let cs = CGColorSpaceCreateDeviceRGB()
        let cClear = CGColor(colorSpace: cs, components: [0.02, 0.03, 0.05, 0.0])!
        let cScrim = CGColor(colorSpace: cs, components: [0.02, 0.03, 0.05, 0.64 * alpha])!
        if let grad = CGGradient(colorsSpace: cs, colors: [cClear, cScrim] as CFArray, locations: [0.0, 1.0]) {
            ctx.saveGState()
            ctx.drawLinearGradient(grad, start: cgPt(0, CGFloat(H) - 160), end: cgPt(0, CGFloat(H)), options: [])
            ctx.restoreGState()
        }
        let cFont = makeFont("PingFangSC-Semibold", size: 34, weight: .semibold)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 10, color: CGColor(gray: 0.0, alpha: 0.85 * alpha))
        drawText(ctx, cue.text, x: CGFloat(W) / 2, yTop: 992, font: cFont, color: cWhite.ns(0.98), align: "center", alpha: alpha)
        ctx.restoreGState()
        return
    }
    let tw = measureText(cue.text, font: fSubBar).width
    let pw = tw + 84, ph: CGFloat = 64
    let px = (CGFloat(W) - pw) / 2, py: CGFloat = 954
    let fill = dark ? theme.bgDarkCard.color(0.92 * alpha) : theme.bgDark.color(0.90 * alpha)
    let stroke = theme.accentSoft.color(0.35 * alpha)
    drawRoundedRect(ctx, px, py, pw, ph, radius: 32, fill: fill, stroke: stroke, lineWidth: 1.4, shadowAlpha: 0.22 * alpha, shadowBlur: 18, shadowY: -6)
    drawText(ctx, cue.text, x: CGFloat(W) / 2, yTop: py + 12, font: fSubBar, color: cWhite.ns(1.0), align: "center", alpha: alpha)
}

// Fast Sub-Second Single-Frame Preview (--preview-at <sec> <out.png>)
if let pIdx = CommandLine.arguments.firstIndex(of: "--preview-at"), pIdx + 2 < CommandLine.arguments.count {
    let pt = Double(CommandLine.arguments[pIdx + 1]) ?? 0.0
    let pngOut = CommandLine.arguments[pIdx + 2]
    let bpr = outW * 4
    let rawBuf = UnsafeMutableRawPointer.allocate(byteCount: bpr * outH, alignment: 64)
    defer { rawBuf.deallocate() }
    let ctx = CGContext(data: rawBuf, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: bpr,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
    if outScale != 1.0 { ctx.scaleBy(x: outScale, y: outScale) }
    let idx = sb.scenes.firstIndex(where: { pt >= $0.start && pt < $0.end }) ?? (sb.scenes.count - 1)
    let sc = sb.scenes[idx]
    renderScene(ctx, sc: sc, idx: idx, t: pt)
    drawSubtitle(ctx, t: pt, dark: sc.dark ?? isDarkTheme)
    let url = URL(fileURLWithPath: (pngOut as NSString).expandingTildeInPath)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
    print("Preview frame @ \(pt)s (\(outW)x\(outH)) -> \(pngOut)")
    exit(0)
}

// MARK: - Render & Pipe to FFmpeg (Full BT.709 VUI, High-Sharpness UI Profile)
try FileManager.default.createDirectory(at: URL(fileURLWithPath: outPath).deletingLastPathComponent(), withIntermediateDirectories: true)

let ff = Process()
ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
ff.arguments = [
    "-y", "-hide_banner", "-loglevel", "error",
    "-f", "rawvideo", "-vcodec", "rawvideo", "-pix_fmt", "bgra", "-s", "\(outW)x\(outH)", "-r", "\(FPS)", "-i", "-",
    "-i", bgmPath,
    "-map", "0:v:0", "-map", "1:a:0",
    "-c:v", "libx264", "-preset", "medium", "-crf", "15", "-pix_fmt", "yuv420p",
    "-x264-params", "colorprim=bt709:transfer=bt709:colormatrix=bt709:deblock=-1,-1:aq-mode=3",
    "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-color_range", "tv",
    "-c:a", "aac", "-ar", "48000", "-b:a", "192k", "-shortest", "-movflags", "+faststart",
    outPath
]
let pipe = Pipe()
ff.standardInput = pipe
try ff.run()

let bpr = outW * 4
let rawBuf = UnsafeMutableRawPointer.allocate(byteCount: bpr * outH, alignment: 64)
defer { rawBuf.deallocate() }
let ctx = CGContext(data: rawBuf, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: bpr,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
if outScale != 1.0 { ctx.scaleBy(x: outScale, y: outScale) }

print("Rendering \(sb.product) [\(sb.theme)] \(outW)x\(outH) \(totalFrames) frames (\(sb.duration_sec)s) -> \(outPath)")
for f in 0..<totalFrames {
    let t = Double(f) / Double(FPS)
    autoreleasepool {
        let idx = sb.scenes.firstIndex(where: { t >= $0.start && t < $0.end }) ?? (sb.scenes.count - 1)
        let sc = sb.scenes[idx]
        renderScene(ctx, sc: sc, idx: idx, t: t)
        drawSubtitle(ctx, t: t, dark: sc.dark ?? isDarkTheme)
    }
    pipe.fileHandleForWriting.write(Data(bytesNoCopy: rawBuf, count: bpr * outH, deallocator: .none))
}
pipe.fileHandleForWriting.closeFile()
ff.waitUntilExit()
guard ff.terminationStatus == 0 else { fatalError("FFmpeg exited \(ff.terminationStatus)") }
print("Done: \(outPath)")
