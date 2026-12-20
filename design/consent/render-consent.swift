// Rendert Vorschläge für den Zustimmungs-Hinweis vor KI-Funktionen (Claude von Anthropic) und nomis Stimme (ElevenLabs).
// A: einmal beim Start, B: im Moment der ersten Nutzung, C: Chefi fragt im Chat.
// Chefi und Zeichenhilfen wie in design/cooking/render-voice-control.swift.
// Aufruf: swift design/consent/render-consent.swift Nomi/Resources/Fonts design/consent/zustimmung.png
import AppKit
import CoreText

let args = CommandLine.arguments
for f in try! FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: args[1]), includingPropertiesForKeys: nil) {
    CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
}

func c(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}

let ink: UInt32 = 0x262B28, inkMuted: UInt32 = 0x6E726F, brand: UInt32 = 0xCC335E, canvas: UInt32 = 0xF7F4EE
let cream: UInt32 = 0xFFF6E8, mint: UInt32 = 0xD3E9C8, wood: UInt32 = 0xE2A65A, white: UInt32 = 0xFFFFFF
let mouth: UInt32 = 0x8E1F3E, tongue: UInt32 = 0xF28CA6, blush: UInt32 = 0xF4A0B5, hairline: UInt32 = 0xE6E1D8
let ochre: UInt32 = 0xF2B33D

// MARK: - Chefi (wie render-mascots.swift)

struct Pen {
    let ctx: CGContext
    func shape(_ path: CGPath, _ fill: UInt32?, stroke: Bool = true, width: CGFloat = 4.5) {
        if let fill { ctx.addPath(path); ctx.setFillColor(c(fill)); ctx.fillPath() }
        if stroke {
            ctx.addPath(path); ctx.setStrokeColor(c(ink)); ctx.setLineWidth(width)
            ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.strokePath()
        }
    }
    func line(_ path: CGPath, width: CGFloat = 4.5, color: UInt32 = ink) {
        ctx.addPath(path); ctx.setStrokeColor(c(color)); ctx.setLineWidth(width)
        ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.strokePath()
    }
}

func ellipse(_ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h), transform: nil)
}
func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> CGPath { ellipse(cx, cy, 2 * r, 2 * r) }

func bean(_ cx: CGFloat, _ b: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: cx, y: b))
    p.addCurve(to: CGPoint(x: cx + w / 2, y: b + h * 0.38), control1: CGPoint(x: cx + w * 0.42, y: b), control2: CGPoint(x: cx + w / 2, y: b + h * 0.12))
    p.addCurve(to: CGPoint(x: cx, y: b + h), control1: CGPoint(x: cx + w / 2, y: b + h * 0.78), control2: CGPoint(x: cx + w * 0.34, y: b + h))
    p.addCurve(to: CGPoint(x: cx - w / 2, y: b + h * 0.38), control1: CGPoint(x: cx - w * 0.34, y: b + h), control2: CGPoint(x: cx - w / 2, y: b + h * 0.78))
    p.addCurve(to: CGPoint(x: cx, y: b), control1: CGPoint(x: cx - w / 2, y: b + h * 0.12), control2: CGPoint(x: cx - w * 0.42, y: b))
    p.closeSubpath()
    return p
}

func curve(_ a: (CGFloat, CGFloat), _ ctrl: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: a.0, y: a.1))
    p.addQuadCurve(to: CGPoint(x: b.0, y: b.1), control: CGPoint(x: ctrl.0, y: ctrl.1))
    return p
}

func face(_ pen: Pen, cx: CGFloat, eyeY: CGFloat, spacing: CGFloat, mouthR: CGFloat, wink: Bool = false, surprised: Bool = false) {
    for side in [-1.0, 1.0] as [CGFloat] {
        let x = cx + side * spacing
        if wink && side > 0 {
            pen.line(curve((x - 5.5, eyeY - 1.5), (x, eyeY + 5), (x + 5.5, eyeY - 1.5)), width: 3.5)
        } else {
            pen.shape(circle(x, eyeY, 5.2), ink, stroke: false)
            pen.shape(circle(x + 1.6, eyeY + 1.9, 1.7), white, stroke: false)
        }
        pen.shape(ellipse(cx + side * spacing * 1.75, eyeY - 9, 15, 9), blush, stroke: false)
    }
    let top = eyeY - 4
    if surprised {
        // Rundes „Oh!“ beim Klopfen
        pen.shape(ellipse(cx, top - 6, 11, 13), mouth)
        return
    }
    let m = CGMutablePath()
    m.move(to: CGPoint(x: cx - mouthR, y: top))
    m.addLine(to: CGPoint(x: cx + mouthR, y: top))
    m.addArc(center: CGPoint(x: cx, y: top), radius: mouthR, startAngle: 0, endAngle: .pi, clockwise: true)
    m.closeSubpath()
    pen.shape(m, mouth, stroke: false)
    pen.ctx.saveGState()
    pen.ctx.addPath(m); pen.ctx.clip()
    pen.shape(ellipse(cx + 1, top - mouthR * 0.95, mouthR * 1.3, mouthR * 0.9), tongue, stroke: false)
    pen.ctx.restoreGState()
    pen.shape(m, nil, width: 3.5)
}

struct ChefiPose {
    var spoonTilt: CGFloat = -0.32
    var wink = false
    var waves = false
    /// Linke Pfote fehlt, weil sie gerade an der Scheibe klebt (wird separat davor gezeichnet)
    var pawOnGlass = false
    var surprised = false
}

func paw(_ pen: Pen, _ x: CGFloat, _ y: CGFloat) {
    pen.shape(ellipse(x, y, 22, 18), mint)
    pen.line(curve((x - 5, y + 3), (x, y - 1), (x + 5, y + 3)), width: 2.5)
}

func chefi(_ pen: Pen, _ pose: ChefiPose) {
    let cx: CGFloat = 100, b: CGFloat = 16, w: CGFloat = 130, h: CGFloat = 132
    for side in [-1.0, 1.0] as [CGFloat] { pen.shape(ellipse(cx + side * 30, b + 2, 34, 18), mint) }
    pen.shape(bean(cx, b, w, h), mint)
    pen.shape(ellipse(cx, b + h * 0.3, w * 0.62, h * 0.42), cream)
    if pose.waves {
        for (dx, dy) in [(-12.0, 4.0), (-10.0, 14.0)] as [(CGFloat, CGFloat)] {
            pen.line(curve((cx - 66 + dx, b + 96 + dy), (cx - 72 + dx, b + 102 + dy), (cx - 70 + dx, b + 110 + dy)), width: 3)
        }
        paw(pen, cx - 56, b + 96)
    } else if !pose.pawOnGlass {
        paw(pen, cx - 50, b + 50)
    }
    var hold = CGAffineTransform(translationX: cx + 40, y: b + 20).rotated(by: pose.spoonTilt)
    let handle = CGMutablePath()
    handle.addRoundedRect(in: CGRect(x: -4.5, y: 0, width: 9, height: 78), cornerWidth: 4.5, cornerHeight: 4.5)
    pen.shape(handle.copy(using: &hold)!, wood)
    pen.shape(ellipse(0, 92, 26, 34).copy(using: &hold)!, wood)
    pen.line(curve((-6, 84), (0, 80), (6, 84)).copy(using: &hold)!, width: 3)
    let hand = CGPoint(x: 0, y: 34).applying(hold)
    paw(pen, hand.x, hand.y)
    let top = b + h - 8
    for (x, y, r) in [(cx - 24, top + 30, 20.0), (cx + 24, top + 30, 20.0), (cx, top + 42, 24.0)] as [(CGFloat, CGFloat, CGFloat)] {
        pen.shape(circle(x, y, r), white)
    }
    let band = CGMutablePath()
    band.addRoundedRect(in: CGRect(x: cx - 34, y: top, width: 68, height: 22), cornerWidth: 6, cornerHeight: 6)
    pen.shape(band, brand)
    face(pen, cx: cx, eyeY: b + h * 0.62, spacing: 18, mouthR: 10, wink: pose.wink, surprised: pose.surprised)
}

// MARK: - Bogen

let W = 1900, H = 2040
let ctx = CGContext(data: nil, width: W * 2, height: H * 2, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.scaleBy(x: 2, y: 2)
ctx.setFillColor(c(0xEFEBE3)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
let pen = Pen(ctx: ctx)
let mist: UInt32 = 0xE9EEE8, surface: UInt32 = 0xFCFAF6, sage: UInt32 = 0x7FA77A

func text(_ s: String, _ font: String, _ size: CGFloat, _ color: UInt32, _ x: CGFloat, _ y: CGFloat, alpha: CGFloat = 1, centered: Bool = false) {
    let f = CTFontCreateWithName(font as CFString, size, nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c(color, alpha)]))
    var px = x
    if centered { px -= CTLineGetTypographicBounds(line, nil, nil, nil) / 2 }
    ctx.textPosition = CGPoint(x: px, y: y); CTLineDraw(line, ctx)
}
func width(_ s: String, _ font: String, _ size: CGFloat) -> CGFloat {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: CTFontCreateWithName(font as CFString, size, nil)]))
    return CTLineGetTypographicBounds(line, nil, nil, nil)
}
func paragraph(_ s: String, _ font: String, _ size: CGFloat, _ color: UInt32, _ rect: CGRect, spacing: CGFloat = 5) {
    let style = NSMutableParagraphStyle(); style.lineSpacing = spacing
    let attr = NSAttributedString(string: s, attributes: [.font: CTFontCreateWithName(font as CFString, size, nil), .foregroundColor: c(color), .paragraphStyle: style])
    CTFrameDraw(CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(attr), CFRange(), CGPath(rect: rect, transform: nil), nil), ctx)
}
func rounded(_ r: CGRect, _ radius: CGFloat, _ fill: UInt32, alpha: CGFloat = 1) {
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.setFillColor(c(fill, alpha)); ctx.fillPath()
}

func drawChefi(_ pose: ChefiPose, cx: CGFloat, bottom: CGFloat, s: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: cx - 100 * s, y: bottom); ctx.scaleBy(x: s, y: s)
    chefi(pen, pose)
    ctx.restoreGState()
}

/// Mikrofon-Symbol, Mitte (x, y), Höhe h
func mic(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat, _ color: UInt32) {
    let w = h * 0.42
    rounded(CGRect(x: x - w / 2, y: y - h * 0.05, width: w, height: h * 0.55), w / 2, color)
    ctx.setStrokeColor(c(color)); ctx.setLineWidth(h * 0.1); ctx.setLineCap(.round)
    ctx.addArc(center: CGPoint(x: x, y: y + h * 0.15), radius: h * 0.34, startAngle: .pi * 1.05, endAngle: .pi * 1.95, clockwise: false)
    ctx.strokePath()
    ctx.move(to: CGPoint(x: x, y: y - h * 0.2)); ctx.addLine(to: CGPoint(x: x, y: y - h * 0.4)); ctx.strokePath()
}

/// Pegel: kleine Balken
func levels(_ x: CGFloat, _ y: CGFloat, _ heights: [CGFloat], _ color: UInt32) {
    for (i, h) in heights.enumerated() {
        rounded(CGRect(x: x + CGFloat(i) * 6, y: y - h / 2, width: 3.5, height: h), 1.75, color)
    }
}

/// Sprechblase mit Spitze nach unten links (tail = Punkt der Spitze)
func bubble(_ r: CGRect, tail: CGPoint, fill: UInt32 = white, lines: [(String, String, CGFloat, UInt32)]) {
    let p = CGMutablePath()
    p.addRoundedRect(in: r, cornerWidth: 18, cornerHeight: 18)
    let t = CGMutablePath()
    t.move(to: CGPoint(x: tail.x + 6, y: r.minY + 2)); t.addLine(to: tail); t.addLine(to: CGPoint(x: tail.x + 26, y: r.minY + 2)); t.closeSubpath()
    ctx.addPath(p); ctx.addPath(t); ctx.setFillColor(c(fill)); ctx.fillPath()
    var y = r.maxY - 26
    for (s, font, size, color) in lines {
        text(s, font, size, color, r.minX + 14, y)
        y -= size + 8
    }
}

let phoneW: CGFloat = 250, phoneH: CGFloat = 470
func phone(_ i: Int, row: CGFloat, _ draw: (CGRect) -> Void) -> CGRect {
    let r = CGRect(x: 60 + CGFloat(i) * 300, y: row, width: phoneW, height: phoneH)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 34, cornerHeight: 34, transform: nil)); ctx.clip()
    draw(r)
    ctx.restoreGState()
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 34, cornerHeight: 34, transform: nil))
    ctx.setStrokeColor(c(ink, 0.85)); ctx.setLineWidth(5); ctx.strokePath()
    return r
}

func caption(_ r: CGRect, _ n: String, _ title: String, _ note: String) {
    text(n, "BricolageGrotesque96pt-ExtraBold", 19, brand, r.minX, r.minY - 32)
    text(title, "DMSans-SemiBold", 15, ink, r.minX + 26, r.minY - 30)
    text(note, "DMSans-Regular", 12.5, inkMuted, r.minX + 26, r.minY - 49)
}

// MARK: - Inhalt

/// Hauptscreen-Kopf in Himbeere mit Wortmarke und Headline
func mainHead(_ r: CGRect, _ title: String) {
    ctx.setFillColor(c(canvas)); ctx.fill(r)
    let head = CGRect(x: r.minX, y: r.maxY - 128, width: r.width, height: 128)
    ctx.addPath(CGPath(roundedRect: head.insetBy(dx: 0, dy: -30).offsetBy(dx: 0, dy: 30), cornerWidth: 26, cornerHeight: 26, transform: nil))
    ctx.setFillColor(c(brand)); ctx.fillPath()
    text("nomi", "DynaPuff-Bold", 22, white, r.minX + 18, r.maxY - 52)
    rounded(CGRect(x: r.maxX - 44, y: r.maxY - 62, width: 28, height: 28), 14, white, alpha: 0.22)
    text("A", "DMSans-SemiBold", 13, white, r.maxX - 30, r.maxY - 53, centered: true)
    text(title, "BricolageGrotesque96pt-ExtraBold", 26, white, r.minX + 18, r.maxY - 106)
}

func button(_ b: CGRect, _ label: String, dark: Bool) {
    if dark {
        rounded(b, b.height / 2, ink)
        text(label, "DMSans-SemiBold", 13, canvas, b.midX, b.minY + b.height / 2 - 5, centered: true)
    } else {
        ctx.addPath(CGPath(roundedRect: b.insetBy(dx: 0.75, dy: 0.75), cornerWidth: b.height / 2, cornerHeight: b.height / 2, transform: nil))
        ctx.setStrokeColor(c(ink)); ctx.setLineWidth(1.5); ctx.strokePath()
        text(label, "DMSans-SemiBold", 13, ink, b.midX, b.minY + b.height / 2 - 5, centered: true)
    }
}

func toggle(_ x: CGFloat, _ y: CGFloat, on: Bool) {
    rounded(CGRect(x: x, y: y, width: 38, height: 22), 11, on ? sage : hairline)
    pen.shape(circle(on ? x + 27 : x + 11, y + 11, 9), white, stroke: false)
}

/// Ein Eintrag „was geht wohin“: Punkt, Titel, Text
func fact(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ title: String, _ body: String, color: UInt32 = brand) -> CGFloat {
    pen.shape(circle(x + 4, y + 5, 4), color, stroke: false)
    text(title, "DMSans-SemiBold", 12.5, ink, x + 14, y)
    paragraph(body, "DMSans-Regular", 11, inkMuted, CGRect(x: x + 14, y: y - 52, width: w - 14, height: 48), spacing: 2)
    return y - 62
}

/// Unten aufgehendes Blatt über abgedunkeltem Hintergrund
func sheet(_ r: CGRect, height: CGFloat) -> CGRect {
    ctx.setFillColor(c(ink, 0.35)); ctx.fill(r)
    let s = CGRect(x: r.minX, y: r.minY - 30, width: r.width, height: height + 30)
    rounded(s, 26, surface)
    rounded(CGRect(x: r.midX - 18, y: r.minY + height - 12, width: 36, height: 4), 2, hairline)
    return CGRect(x: r.minX, y: r.minY, width: r.width, height: height)
}

/// Chat-Blase (rechts = eigene Nachricht)
func chat(_ r: CGRect, _ s: String, y: CGFloat, mine: Bool) {
    let w = min(width(s, "DMSans-Regular", 12.5) + 26, r.width - 60)
    let b = CGRect(x: mine ? r.maxX - 14 - w : r.minX + 14, y: y, width: w, height: 34)
    rounded(b, 17, mine ? ink : white)
    text(s, "DMSans-Regular", 12.5, mine ? canvas : ink, b.minX + 13, b.minY + 12)
}

func chatScreen(_ r: CGRect) {
    mainHead(r, "Was essen wir?")
    chat(r, "Was Schnelles für morgen?", y: r.minY + 92, mine: true)
    // Eingabe unten
    let field = CGRect(x: r.minX + 14, y: r.minY + 22, width: r.width - 64, height: 40)
    rounded(field, 20, white)
    text("Frag nomi …", "DMSans-Regular", 12.5, inkMuted, field.minX + 14, field.minY + 14)
    pen.shape(circle(r.maxX - 32, r.minY + 42, 18), brand, stroke: false)
    mic(r.maxX - 32, r.minY + 42, 15, white)
}

text("Zustimmung vor KI und Stimme", "BricolageGrotesque96pt-ExtraBold", 40, ink, 60, CGFloat(H) - 70)
text("Apple verlangt, dass nomi sagt, was an Claude (Anthropic) und ElevenLabs geht, und vorher ausdrücklich fragt. Drei Wege dahin:",
     "DMSans-Regular", 17, inkMuted, 60, CGFloat(H) - 104)

// MARK: A · Einmal beim Start
let rowA: CGFloat = 1360
text("A · EINMAL BEIM START", "DMMono-Regular", 13, ink, 60, rowA + phoneH + 22)
var r = phone(0, row: rowA) { r in
    ctx.setFillColor(c(canvas)); ctx.fill(r)
    drawChefi(ChefiPose(spoonTilt: -0.2, waves: true), cx: r.midX, bottom: r.maxY - 150, s: 0.62)
    text("Bevor nomi mitdenkt", "BricolageGrotesque96pt-ExtraBold", 21, ink, r.midX, r.maxY - 180, centered: true)
    paragraph("Für Antworten, Vorschläge und den Import nutzt nomi KI. Du entscheidest:", "DMSans-Regular", 11.5, inkMuted,
              CGRect(x: r.minX + 20, y: r.maxY - 236, width: r.width - 40, height: 44), spacing: 2)
    for (i, (t, d, on)) in [("KI-Antworten", "Claude von Anthropic (USA)", true), ("nomis Stimme", "ElevenLabs (USA)", false)].enumerated() {
        let card = CGRect(x: r.minX + 14, y: r.maxY - 300 - CGFloat(i) * 64, width: r.width - 28, height: 56)
        rounded(card, 16, white)
        text(t, "DMSans-SemiBold", 13, ink, card.minX + 14, card.maxY - 24)
        text(d, "DMSans-Regular", 10.5, inkMuted, card.minX + 14, card.minY + 12)
        toggle(card.maxX - 52, card.midY - 11, on: on)
    }
    button(CGRect(x: r.minX + 14, y: r.minY + 46, width: r.width - 28, height: 42), "Weiter", dark: true)
    text("Was genau gesendet wird", "DMSans-Medium", 11, brand, r.midX, r.minY + 22, centered: true)
}
caption(r, "1", "Neuer Schritt nach der Anmeldung", "Schalter je Dienst, alles aus = ohne KI")
r = phone(1, row: rowA) { r in
    chatScreen(r)
    let card = CGRect(x: r.minX + 14, y: r.minY + 140, width: r.width - 28, height: 170)
    rounded(card, 18, white)
    text("KI IST AUS", "DMMono-Medium", 10, brand, card.minX + 16, card.maxY - 26)
    paragraph("nomi kann ohne KI nicht antworten. Einschalten kannst du sie im Profil unter „KI und Stimme“.",
              "DMSans-Regular", 12, ink, CGRect(x: card.minX + 16, y: card.minY + 56, width: card.width - 32, height: 80), spacing: 2)
    button(CGRect(x: card.minX + 16, y: card.minY + 14, width: 130, height: 34), "Einschalten", dark: true)
}
caption(r, "2", "Ohne Zustimmung", "KI-Stellen zeigen, wie man sie einschaltet")

// MARK: B · Im Moment der ersten Nutzung
let rowB: CGFloat = 740
text("B · BEIM ERSTEN MAL, GENAU DORT", "DMMono-Regular", 13, ink, 60, rowB + phoneH + 22)
r = phone(0, row: rowB) { r in
    chatScreen(r)
    let s = sheet(r, height: 340)
    ctx.saveGState(); ctx.clip(to: CGRect(x: r.minX, y: s.maxY - 4, width: r.width, height: 60))
    drawChefi(ChefiPose(spoonTilt: -0.25), cx: r.maxX - 58, bottom: s.maxY - 38, s: 0.36)
    ctx.restoreGState()
    text("NOMI FRAGT KURZ", "DMMono-Medium", 10, brand, s.minX + 18, s.maxY - 34)
    text("Darf nomi dafür KI nutzen?", "BricolageGrotesque24pt-Bold", 17, ink, s.minX + 18, s.maxY - 58)
    var y = s.maxY - 92
    y = fact(s.minX + 18, y, s.width - 36, "An Claude von Anthropic (USA)", "Deine Nachricht, eure Rezepte, Plan, Einkaufsliste und Vornamen im Haushalt.")
    y = fact(s.minX + 18, y, s.width - 36, "Nicht fürs Training", "Anthropic nutzt es nicht für seine Modelle. Mehr in der Datenschutzerklärung.", color: sage)
    button(CGRect(x: s.minX + 14, y: s.minY + 64, width: s.width - 28, height: 40), "Einverstanden", dark: true)
    button(CGRect(x: s.minX + 14, y: s.minY + 16, width: s.width - 28, height: 40), "Lieber nicht", dark: false)
}
caption(r, "1", "Erste Frage an nomi", "auch bei Vorschlägen, Import, Kochfrage")
r = phone(1, row: rowB) { r in
    chatScreen(r)
    let s = sheet(r, height: 250)
    text("NOMIS STIMME", "DMMono-Medium", 10, brand, s.minX + 18, s.maxY - 34)
    text("Soll nomi mit eigener", "BricolageGrotesque24pt-Bold", 17, ink, s.minX + 18, s.maxY - 58)
    text("Stimme sprechen?", "BricolageGrotesque24pt-Bold", 17, ink, s.minX + 18, s.maxY - 79)
    paragraph("Dafür geht der Text von nomis Antwort an ElevenLabs (USA). Sonst liest dein iPhone vor.",
              "DMSans-Regular", 11.5, inkMuted, CGRect(x: s.minX + 18, y: s.maxY - 150, width: s.width - 36, height: 56), spacing: 2)
    button(CGRect(x: s.minX + 14, y: s.minY + 64, width: s.width - 28, height: 40), "Ja, mit nomis Stimme", dark: true)
    button(CGRect(x: s.minX + 14, y: s.minY + 16, width: s.width - 28, height: 40), "iPhone-Stimme", dark: false)
}
caption(r, "2", "Erste gesprochene Antwort", "nur wer nomi zuhört, wird gefragt")
r = phone(2, row: rowB) { r in
    ctx.setFillColor(c(canvas)); ctx.fill(r)
    text("Haushalt", "BricolageGrotesque96pt-ExtraBold", 24, ink, r.minX + 18, r.maxY - 70)
    text("KI UND STIMME", "DMMono-Regular", 10, inkMuted, r.minX + 18, r.maxY - 112)
    let card = CGRect(x: r.minX + 14, y: r.maxY - 250, width: r.width - 28, height: 126)
    rounded(card, 18, white)
    text("KI-Antworten", "DMSans-SemiBold", 13, ink, card.minX + 14, card.maxY - 28)
    text("Claude von Anthropic", "DMSans-Regular", 10.5, inkMuted, card.minX + 14, card.maxY - 44)
    toggle(card.maxX - 52, card.maxY - 44, on: true)
    ctx.setFillColor(c(hairline)); ctx.fill(CGRect(x: card.minX + 14, y: card.midY, width: card.width - 28, height: 1))
    text("nomis Stimme", "DMSans-SemiBold", 13, ink, card.minX + 14, card.minY + 34)
    text("ElevenLabs", "DMSans-Regular", 10.5, inkMuted, card.minX + 14, card.minY + 18)
    toggle(card.maxX - 52, card.minY + 18, on: false)
    paragraph("Gilt nur für dich. Ausgeschaltet fragt nomi beim nächsten Mal wieder.", "DMSans-Regular", 11, inkMuted,
              CGRect(x: r.minX + 18, y: r.maxY - 300, width: r.width - 36, height: 40), spacing: 2)
    text("Konto löschen", "DMSans-Medium", 12.5, 0xC2452D, r.minX + 18, r.minY + 40)
}
caption(r, "3", "Später ändern", "im Profil, für A, B und C gleich")

// MARK: C · Chefi fragt im Chat
let rowC: CGFloat = 120
text("C · CHEFI FRAGT IM CHAT", "DMMono-Regular", 13, ink, 60, rowC + phoneH + 22)
r = phone(0, row: rowC) { r in
    mainHead(r, "Hallo!")
    drawChefi(ChefiPose(spoonTilt: -0.2, wink: true), cx: r.minX + 40, bottom: r.minY + 236, s: 0.3)
    let b = CGRect(x: r.minX + 72, y: r.minY + 150, width: r.width - 86, height: 150)
    rounded(b, 18, white)
    paragraph("Damit ich antworten kann, schicke ich eure Nachrichten, Rezepte, Plan und Liste an Claude von Anthropic. Fürs Training nutzt Anthropic das nicht. Okay?",
              "DMSans-Regular", 11.5, ink, b.insetBy(dx: 12, dy: 10), spacing: 2)
    button(CGRect(x: r.minX + 72, y: r.minY + 104, width: 74, height: 34), "Klar, los", dark: true)
    button(CGRect(x: r.minX + 152, y: r.minY + 104, width: 88, height: 34), "Lieber nicht", dark: false)
}
caption(r, "1", "Erste Nachricht von nomi", "Antwort per Chip, Stimme später genauso")
r = phone(1, row: rowC) { r in
    mainHead(r, "Rezepte")
    let banner = CGRect(x: r.minX + 14, y: r.maxY - 214, width: r.width - 28, height: 66)
    rounded(banner, 16, cream)
    text("Import braucht KI", "DMSans-SemiBold", 13, ink, banner.minX + 14, banner.maxY - 26)
    text("Sag nomi im Chat kurz Bescheid →", "DMSans-Medium", 11.5, brand, banner.minX + 14, banner.minY + 14)
    for i in 0..<2 {
        rounded(CGRect(x: r.minX + 14 + CGFloat(i) * 116, y: r.maxY - 390, width: 106, height: 150), 16, white)
    }
}
caption(r, "2", "Andere Stellen", "verweisen auf den Chat")

// MARK: - Rechte Spalte
let colX: CGFloat = 1000
let card = CGRect(x: colX, y: 1100, width: 840, height: 740)
rounded(card, 28, white)
text("Was wohin geht", "BricolageGrotesque24pt-Bold", 24, ink, card.minX + 32, card.maxY - 54)
text("Nur wenn die Person zugestimmt hat. Gilt pro Person, nicht pro Haushalt.", "DMSans-Regular", 14, inkMuted, card.minX + 32, card.maxY - 82)
let flows: [(String, String, String)] = [
    ("Fragen an nomi", "Claude", "Nachricht, Rezepte, Plan, Liste, Vornamen"),
    ("Vorschläge (Heute)", "Claude", "Wünsche, Sammlung, Kochhistorie"),
    ("Rezept-Import", "Claude", "Link-Inhalt, Fotos, Handschrift"),
    ("Fragen beim Kochen", "Claude", "Frage und das gerade gekochte Rezept"),
    ("Vorlesen", "ElevenLabs", "nur der Text von nomis Antwort"),
    ("„Hey nomi, weiter“ & Co.", "—", "bleibt auf dem Gerät"),
    ("Liste, Plan, Rezepte ohne KI", "—", "gehen nirgendwo hin außer Supabase (EU)"),
]
var y = card.maxY - 136
for (what, to, data) in flows {
    text(what, "DMSans-SemiBold", 16, ink, card.minX + 32, y)
    text(to, "DMMono-Medium", 13, to == "—" ? inkMuted : brand, card.minX + 300, y + 1)
    text(data, "DMSans-Regular", 14, inkMuted, card.minX + 430, y + 1)
    ctx.setFillColor(c(hairline)); ctx.fill(CGRect(x: card.minX + 32, y: y - 18, width: card.width - 64, height: 1))
    y -= 56
}
paragraph("Ohne Zustimmung: nomi-Chat, Vorschläge, Import und Kochfragen zeigen, wie man die KI einschaltet. Einkaufsliste, Wochenplan, Rezepte, Timer und „Hey nomi, weiter“ gehen weiter. Ohne Stimme liest das iPhone vor.",
          "DMSans-Regular", 14, inkMuted, CGRect(x: card.minX + 32, y: card.minY + 24, width: card.width - 64, height: y - card.minY - 20))

text("★", "DMSans-SemiBold", 22, ochre, colX, 1020)
paragraph("Empfehlung: B. Gefragt wird genau dann, wenn etwas an Claude oder ElevenLabs gehen würde – so versteht man, wofür, und wer nie KI nutzt, wird nie gefragt. Die Stimme ist eine eigene, spätere Frage: Wer nur tippt, sieht sie nie. A blockiert den Einstieg mit einer Entscheidung, die man da noch nicht einordnen kann; C ist charmant, erreicht aber Import und Vorschläge nur über einen Umweg.",
          "DMSans-Medium", 17, ink, CGRect(x: colX + 30, y: 790, width: 810, height: 250))
paragraph("Bestehende Konten (ihr zwei) werden beim nächsten KI-Aufruf einmal gefragt. Die Wahl liegt pro Person auf dem Server, damit sie auf iPhone und Küchen-iPad gleich gilt – die Functions prüfen sie zusätzlich, damit niemand an der App vorbei Daten an Claude schickt.",
          "DMSans-Regular", 15, inkMuted, CGRect(x: colX + 30, y: 610, width: 810, height: 170))

let out = URL(fileURLWithPath: args[2])
try! FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: out)
print("geschrieben: \(args[2])")
