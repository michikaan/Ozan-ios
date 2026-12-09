import AVFoundation
import Combine
import MediaPlayer
import UIKit

enum SleepTimer: Equatable, Hashable {
    case off
    case minutes(Int)
    case endOfStory

    var label: String {
        switch self {
        case .off: return "Kapalı"
        case .minutes(let m): return "\(m) dk"
        case .endOfStory: return "Hikaye bitince"
        }
    }
    static let choices: [SleepTimer] = [.off, .minutes(15), .minutes(30), .minutes(45), .minutes(60), .endOfStory]
}

/// Hikayeyi çalar: varsa gömülü yapay zeka seslendirmesini, yoksa iPhone'un Türkçe sesini.
@MainActor
final class Player: NSObject, ObservableObject {
    @Published private(set) var story: Story?
    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var paragraph = 0
    @Published private(set) var usesDeviceVoice = false

    @Published var timer: SleepTimer = .off { didSet { armTimer() } }
    @Published private(set) var timerRemaining: TimeInterval?

    let ambient = AmbientPlayer()
    private var ambientSink: AnyCancellable?

    private var audio: AVAudioPlayer?
    private let synth = AVSpeechSynthesizer()
    private var ticker: Timer?
    private var timerDeadline: Date?
    private var fading = false
    private let fadeLength: TimeInterval = 45

    override init() {
        super.init()
        synth.delegate = self
        ambientSink = ambient.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        configureSession()
        configureRemote()
        NotificationCenter.default.addObserver(
            self, selector: #selector(interrupted(_:)),
            name: AVAudioSession.interruptionNotification, object: nil)
        if let raw = UserDefaults.standard.string(forKey: "ambient"), let k = AmbientKind(rawValue: raw) {
            ambient.kind = .none
            pendingAmbient = k
        }
        let lvl = UserDefaults.standard.float(forKey: "ambientLevel")
        if lvl > 0 { ambient.level = lvl }
    }

    /// Uygulama açılır açılmaz ses çalmasın diye seçili arka plan sesi ilk oynatmada başlatılır.
    private var pendingAmbient: AmbientKind?

    var progress: Double {
        if usesDeviceVoice, let s = story { return Double(paragraph) / Double(max(1, s.paragraphs.count)) }
        return duration > 0 ? elapsed / duration : 0
    }

    // MARK: - Oturum

    private func configureSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .spokenAudio, options: [])
    }

    private func activate() { try? AVAudioSession.sharedInstance().setActive(true) }

    @objc private func interrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began { pause() }
    }

    // MARK: - Oynatma

    func open(_ s: Story, autoplay: Bool = true) {
        if story?.id == s.id { if autoplay && !isPlaying { play() }; return }
        stopAll(save: true)
        story = s
        elapsed = 0; duration = 0; paragraph = 0
        if let url = s.localAudioURL, let p = try? AVAudioPlayer(contentsOf: url) {
            usesDeviceVoice = false
            p.delegate = self
            p.prepareToPlay()
            audio = p
            duration = p.duration
            let saved = UserDefaults.standard.double(forKey: "pos.\(s.id)")
            if saved > 5 && saved < p.duration - 20 { p.currentTime = saved; elapsed = saved }
        } else {
            usesDeviceVoice = true
            audio = nil
            let saved = UserDefaults.standard.integer(forKey: "para.\(s.id)")
            if saved < s.paragraphs.count - 1 { paragraph = saved }
            duration = Double(s.minutes * 60)
        }
        UserDefaults.standard.set(s.id, forKey: "lastStory")
        updateNowPlaying()
        if autoplay { play() }
    }

    func play() {
        guard let s = story else { return }
        activate()
        if let k = pendingAmbient { pendingAmbient = nil; ambient.kind = k }
        ambient.resume()
        if fading { restoreVolume() }
        if usesDeviceVoice {
            if synth.isPaused { synth.continueSpeaking() } else if !synth.isSpeaking { speak(from: paragraph, in: s) }
        } else {
            audio?.play()
        }
        isPlaying = true
        startTicker()
        if timer != .off && timerDeadline == nil { armTimer() }
        updateNowPlaying()
    }

    func pause() {
        if usesDeviceVoice { synth.pauseSpeaking(at: .word) } else { audio?.pause() }
        isPlaying = false
        save()
        updateNowPlaying()
    }

    func toggle() { isPlaying ? pause() : play() }

    /// Hem hikayeyi hem arka plan sesini durdurur (uyku zamanlayıcısı sonu).
    func sleepNow() {
        pause()
        ambient.stop()
        timerDeadline = nil
        timerRemaining = nil
        timer = .off
        restoreVolume()
        stopTicker()
    }

    func skip(_ seconds: TimeInterval) {
        guard let s = story else { return }
        if usesDeviceVoice {
            let step = seconds > 0 ? 1 : -1
            let target = min(max(0, paragraph + step), s.paragraphs.count - 1)
            synth.stopSpeaking(at: .immediate)
            paragraph = target
            if isPlaying { speak(from: target, in: s) }
        } else if let a = audio {
            a.currentTime = min(max(0, a.currentTime + seconds), max(0, a.duration - 1))
            elapsed = a.currentTime
        }
        updateNowPlaying()
    }

    func seek(to fraction: Double) {
        guard let s = story else { return }
        if usesDeviceVoice {
            let target = min(s.paragraphs.count - 1, Int(Double(s.paragraphs.count) * fraction))
            synth.stopSpeaking(at: .immediate)
            paragraph = target
            if isPlaying { speak(from: target, in: s) }
        } else if let a = audio {
            a.currentTime = a.duration * fraction
            elapsed = a.currentTime
        }
        updateNowPlaying()
    }

    func restart() { seek(to: 0) }

    private func stopAll(save shouldSave: Bool) {
        if shouldSave { save() }
        synth.stopSpeaking(at: .immediate)
        audio?.stop()
        audio = nil
        isPlaying = false
    }

    private func save() {
        guard let s = story else { return }
        if usesDeviceVoice { UserDefaults.standard.set(paragraph, forKey: "para.\(s.id)") }
        else { UserDefaults.standard.set(audio?.currentTime ?? 0, forKey: "pos.\(s.id)") }
        UserDefaults.standard.set(ambient.kind.rawValue, forKey: "ambient")
        UserDefaults.standard.set(ambient.level, forKey: "ambientLevel")
    }

    private func finished() {
        guard let s = story else { return }
        isPlaying = false
        UserDefaults.standard.removeObject(forKey: "pos.\(s.id)")
        UserDefaults.standard.removeObject(forKey: "para.\(s.id)")
        if usesDeviceVoice { paragraph = 0 } else { elapsed = 0; audio?.currentTime = 0 }
        if timer == .endOfStory {
            // Hikaye bitti: arka plan sesini yavaşça kıs ve kapat.
            timerDeadline = Date().addingTimeInterval(20)
            fadeLengthOverride = 20
        }
        updateNowPlaying()
    }

    // MARK: - Cihaz sesi

    private lazy var voice: AVSpeechSynthesisVoice? = {
        let tr = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("tr") }
        return tr.first { $0.quality == .premium } ?? tr.first { $0.quality == .enhanced } ?? tr.first
            ?? AVSpeechSynthesisVoice(language: "tr-TR")
    }()

    var deviceVoiceQuality: String {
        switch voice?.quality {
        case .premium: return "Premium"
        case .enhanced: return "Gelişmiş"
        default: return "Standart"
        }
    }

    private var queueStart = 0

    private func speak(from index: Int, in s: Story) {
        synth.stopSpeaking(at: .immediate)
        queueStart = index
        var flat: [(String, Bool)] = []  // (paragraf, bölümün sonu mu)
        for sec in s.sections { for (i, p) in sec.enumerated() { flat.append((p, i == sec.count - 1)) } }
        for (i, item) in flat.enumerated() where i >= index {
            let u = AVSpeechUtterance(string: item.0)
            u.voice = voice
            u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.86
            u.pitchMultiplier = 0.94
            u.volume = fading ? currentFadeVolume : 1
            u.preUtteranceDelay = i == index ? 0.6 : 0
            u.postUtteranceDelay = item.1 ? 2.6 : 1.0
            synth.speak(u)
        }
    }

    // MARK: - Uyku zamanlayıcısı

    private var fadeLengthOverride: TimeInterval?
    private var currentFadeVolume: Float = 1

    private func armTimer() {
        fadeLengthOverride = nil
        restoreVolume()
        switch timer {
        case .off, .endOfStory:
            timerDeadline = nil
        case .minutes(let m):
            timerDeadline = Date().addingTimeInterval(TimeInterval(m * 60))
        }
        tick()
        if isPlaying { startTicker() }
    }

    private func restoreVolume() {
        fading = false
        currentFadeVolume = 1
        audio?.volume = 1
        ambient.fade = 1
    }

    private func startTicker() {
        guard ticker == nil else { return }
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func stopTicker() { ticker?.invalidate(); ticker = nil }

    private func tick() {
        if let a = audio, !usesDeviceVoice { elapsed = a.currentTime }
        if usesDeviceVoice, let s = story { elapsed = progress * Double(s.minutes * 60) }

        guard let deadline = timerDeadline else {
            timerRemaining = timer == .endOfStory ? max(0, duration - elapsed) : nil
            return
        }
        let left = deadline.timeIntervalSinceNow
        timerRemaining = max(0, left)
        let length = fadeLengthOverride ?? fadeLength
        if left <= 0 {
            sleepNow()
        } else if left < length {
            fading = true
            let v = Float(max(0, left / length))
            currentFadeVolume = v * v
            audio?.volume = currentFadeVolume
            ambient.fade = currentFadeVolume
        }
        if Int(elapsed) % 10 == 0 { updateNowPlaying() }
    }

    // MARK: - Kilit ekranı

    private func configureRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in self?.play(); return .success }
        c.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in self?.toggle(); return .success }
        c.skipForwardCommand.preferredIntervals = [30]
        c.skipForwardCommand.addTarget { [weak self] _ in self?.skip(30); return .success }
        c.skipBackwardCommand.preferredIntervals = [15]
        c.skipBackwardCommand.addTarget { [weak self] _ in self?.skip(-15); return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let self, let e = e as? MPChangePlaybackPositionCommandEvent, self.duration > 0 else { return .commandFailed }
            self.seek(to: e.positionTime / self.duration)
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let s = story else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: s.title,
            MPMediaItemPropertyArtist: "Ozan",
            MPMediaItemPropertyAlbumTitle: s.genre,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let img = UIImage(named: "Cover") {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

extension Player: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.finished() }
    }
}

extension Player: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let text = utterance.speechString
        Task { @MainActor in
            guard let s = self.story, let i = s.paragraphs.firstIndex(of: text) else { return }
            self.paragraph = i
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let text = utterance.speechString
        Task { @MainActor in
            guard let s = self.story, text == s.paragraphs.last, self.isPlaying else { return }
            self.finished()
        }
    }
}
