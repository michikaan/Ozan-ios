import SwiftUI

enum Theme {
    static let bgTop = Color(red: 0.035, green: 0.039, blue: 0.075)
    static let bgBottom = Color(red: 0.067, green: 0.063, blue: 0.125)
    static let card = Color.white.opacity(0.045)
    static let cardStroke = Color.white.opacity(0.07)
    static let text = Color(red: 0.93, green: 0.90, blue: 0.84)
    static let dim = Color(red: 0.56, green: 0.57, blue: 0.66)
    static let amber = Color(red: 0.91, green: 0.72, blue: 0.42)

    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static var background: some View {
        ZStack {
            LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom)
            StarField().opacity(0.55)
        }
        .ignoresSafeArea()
    }

    /// Hikayenin türüne göre küçük bir simge.
    static func symbol(for genre: String) -> String {
        let g = genre.lowercased()
        if g.contains("uzay") { return "sparkles" }
        if g.contains("cyber") { return "building.2" }
        if g.contains("ortaçağ") || g.contains("masal") { return "flame" }
        if g.contains("su alt") || g.contains("deniz") { return "water.waves" }
        if g.contains("yer alt") { return "mountain.2" }
        if g.contains("klasik") { return "book.closed" }
        return "moon.stars"
    }
}

/// Arka planda hafifçe titreşen yıldızlar. Rastgele ama her açılışta aynı.
struct StarField: View {
    private struct Star { let x, y, r, phase: CGFloat }
    private let stars: [Star] = {
        var g = SeededRandom(seed: 7)
        return (0..<70).map { _ in
            Star(x: g.next(), y: g.next() * 0.75, r: 0.4 + g.next() * 1.1, phase: g.next() * 6.28)
        }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 12)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { c, size in
                for s in stars {
                    let a = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * 0.6 + Double(s.phase)))
                    let rect = CGRect(x: s.x * size.width, y: s.y * size.height, width: s.r * 2, height: s.r * 2)
                    c.fill(Path(ellipseIn: rect), with: .color(.white.opacity(a * 0.7)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 }
    mutating func next() -> CGFloat {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return CGFloat(state % 10_000) / 10_000
    }
}

extension TimeInterval {
    var clock: String {
        let s = Int(self.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
