import AVFoundation

/// Hikayenin altında çalan, kodla üretilen arka plan sesleri. Dosya gerektirmez, sonsuza kadar döner.
enum AmbientKind: String, CaseIterable, Identifiable {
    case none, rain, waves, fire, hum
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "Sessiz"
        case .rain: return "Yağmur"
        case .waves: return "Dalga"
        case .fire: return "Şömine"
        case .hum: return "Uğultu"
        }
    }
    var symbol: String {
        switch self {
        case .none: return "speaker.slash"
        case .rain: return "cloud.rain"
        case .waves: return "water.waves"
        case .fire: return "flame"
        case .hum: return "wind"
        }
    }
}

/// Ses iş parçacığında çalışan üreteç. Kilitsiz; değerler tek tek atanır.
final class NoiseGenerator: @unchecked Sendable {
    var kind: AmbientKind = .none
    var sampleRate: Double = 44_100

    // Pembe gürültü (Paul Kellet filtresi) ve kahverengi gürültü durumu
    private var b0 = 0.0, b1 = 0.0, b2 = 0.0, b3 = 0.0, b4 = 0.0, b5 = 0.0, b6 = 0.0
    private var brown = 0.0
    private var phase = 0.0       // dalga için yavaş salınım
    private var lp = 0.0          // yumuşatma filtresi
    private var drop = 0.0        // yağmur damlası / kıvılcım zarfı
    private var dropTone = 0.0
    private var rng = SystemRandomNumberGenerator()

    @inline(__always) private func white() -> Double { Double.random(in: -1...1, using: &rng) }

    @inline(__always) private func pink() -> Double {
        let w = white()
        b0 = 0.99886 * b0 + w * 0.0555179
        b1 = 0.99332 * b1 + w * 0.0750759
        b2 = 0.96900 * b2 + w * 0.1538520
        b3 = 0.86650 * b3 + w * 0.3104856
        b4 = 0.55000 * b4 + w * 0.5329522
        b5 = -0.7616 * b5 - w * 0.0168980
        let p = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362
        b6 = w * 0.115926
        return p * 0.11
    }

    @inline(__always) private func brownian() -> Double {
        brown = (brown + 0.02 * white()) / 1.02
        return brown * 3.5
    }

    func next() -> Float {
        switch kind {
        case .none:
            return 0
        case .hum:
            lp += (brownian() - lp) * 0.08
            return Float(lp * 0.9)
        case .waves:
            // Kabaca 9 saniyede bir gelip giden dalga
            phase += 1.0 / (sampleRate * 9.0)
            if phase > 1 { phase -= 1 }
            let swell = 0.25 + 0.75 * pow(0.5 - 0.5 * cos(2 * .pi * phase), 1.6)
            lp += (pink() - lp) * (0.05 + 0.25 * swell)
            return Float(lp * swell * 1.4)
        case .rain:
            var s = pink() * 0.55
            if Double.random(in: 0...1, using: &rng) < 0.0009 { drop = Double.random(in: 0.2...0.7, using: &rng) }
            drop *= 0.992
            s += white() * drop * 0.35
            lp += (s - lp) * 0.45
            return Float(lp)
        case .fire:
            var s = brownian() * 0.6
            if Double.random(in: 0...1, using: &rng) < 0.00035 {
                drop = Double.random(in: 0.3...1.0, using: &rng)
                dropTone = Double.random(in: 0.2...0.6, using: &rng)
            }
            drop *= 0.985
            s += white() * drop * dropTone
            lp += (s - lp) * 0.3
            return Float(lp)
        }
    }
}

@MainActor
final class AmbientPlayer: ObservableObject {
    @Published var kind: AmbientKind = .none { didSet { apply() } }
    @Published var level: Float = 0.35 { didSet { mixer?.outputVolume = level * fade } }

    /// Uyku zamanlayıcısının kısma çarpanı (0…1).
    var fade: Float = 1 { didSet { mixer?.outputVolume = level * fade } }

    private let engine = AVAudioEngine()
    private let gen = NoiseGenerator()
    private var mixer: AVAudioMixerNode?
    private var built = false

    private func build() {
        guard !built else { return }
        built = true
        let format = engine.outputNode.inputFormat(forBus: 0)
        let rate = format.sampleRate > 0 ? format.sampleRate : 44_100
        gen.sampleRate = rate
        let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let source = Self.makeSource(gen, format: mono)
        let mix = AVAudioMixerNode()
        engine.attach(source)
        engine.attach(mix)
        engine.connect(source, to: mix, format: mono)
        engine.connect(mix, to: engine.mainMixerNode, format: nil)
        mix.outputVolume = level * fade
        mixer = mix
    }

    /// Ses iş parçacığında çağrılır; ana aktöre bağlı olmamalı.
    nonisolated private static func makeSource(_ gen: NoiseGenerator, format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, bufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            for frame in 0..<Int(frameCount) {
                let v = gen.next()
                for buffer in buffers {
                    buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = v
                }
            }
            return noErr
        }
    }

    private func apply() {
        gen.kind = kind
        if kind == .none {
            if engine.isRunning { engine.pause() }
            return
        }
        build()
        if !engine.isRunning { try? engine.start() }
    }

    func resume() { if kind != .none { apply() } }
    func stop() { if engine.isRunning { engine.pause() } }
}
