import SwiftUI

struct PlayerView: View {
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @State private var showText = false
    @State private var darkened = false
    @State private var scrubbing: Double? = nil

    var body: some View {
        ZStack {
            Theme.background
            if let s = player.story {
                VStack(spacing: 0) {
                    topBar
                    if showText { TextPane(story: s) } else { cover(s) }
                    controls
                }
                .padding(.horizontal, 22)
            }
            if darkened { NightCurtain { withAnimation(.easeInOut(duration: 0.6)) { darkened = false } } }
        }
        .statusBarHidden(darkened)
        .persistentSystemOverlays(darkened ? .hidden : .automatic)
    }

    // MARK: Üst

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down").font(.system(size: 20, weight: .medium))
                    .frame(width: 44, height: 44)
            }
            Spacer()
            Button { withAnimation(.easeInOut) { showText.toggle() } } label: {
                Image(systemName: showText ? "moon.stars" : "text.alignleft").font(.system(size: 18))
                    .frame(width: 44, height: 44)
            }
            Button { withAnimation(.easeInOut(duration: 0.8)) { darkened = true } } label: {
                Image(systemName: "moon.zzz").font(.system(size: 18))
                    .frame(width: 44, height: 44)
            }
        }
        .foregroundStyle(Theme.dim)
    }

    private func cover(_ s: Story) -> some View {
        VStack(spacing: 18) {
            Spacer(minLength: 10)
            ZStack {
                Circle().fill(Theme.amber.opacity(0.06)).frame(width: 230, height: 230)
                Circle().stroke(Theme.amber.opacity(0.18), lineWidth: 1).frame(width: 230, height: 230)
                Circle().fill(Theme.amber.opacity(0.10)).frame(width: 150, height: 150)
                    .scaleEffect(player.isPlaying ? 1.08 : 0.96)
                    .animation(player.isPlaying ? .easeInOut(duration: 4).repeatForever(autoreverses: true) : .default,
                               value: player.isPlaying)
                Image(systemName: Theme.symbol(for: s.genre))
                    .font(.system(size: 46, weight: .light))
                    .foregroundStyle(Theme.amber)
            }
            .padding(.bottom, 6)
            Text(s.title)
                .font(Theme.serif(28, .semibold))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
            Text([s.genre, s.mood].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(Theme.dim)
            if player.usesDeviceVoice {
                Label("iPhone sesiyle okunuyor (\(player.deviceVoiceQuality))", systemImage: "iphone")
                    .font(.caption).foregroundStyle(Theme.dim.opacity(0.8))
            }
            Spacer(minLength: 10)
        }
    }

    // MARK: Kontroller

    private var controls: some View {
        VStack(spacing: 20) {
            progressBar
            HStack(spacing: 44) {
                Button { player.skip(-15) } label: { Image(systemName: "gobackward.15").font(.system(size: 26)) }
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(Theme.bgTop)
                        .frame(width: 76, height: 76)
                        .background(Circle().fill(Theme.amber))
                }
                Button { player.skip(30) } label: { Image(systemName: "goforward.30").font(.system(size: 26)) }
            }
            .foregroundStyle(Theme.text)
            sleepRow
            ambientRow
        }
        .padding(.bottom, 18)
    }

    private var progressBar: some View {
        VStack(spacing: 6) {
            Slider(value: Binding(
                get: { scrubbing ?? player.progress },
                set: { scrubbing = $0 }
            ), in: 0...1, onEditingChanged: { editing in
                if !editing, let v = scrubbing { player.seek(to: v); scrubbing = nil }
            })
            .tint(Theme.amber)
            HStack {
                Text(player.elapsed.clock)
                Spacer()
                Text(max(0, player.duration - player.elapsed).clock).monospacedDigit()
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.dim)
        }
    }

    private var sleepRow: some View {
        HStack {
            Image(systemName: "timer").foregroundStyle(Theme.dim)
            Menu {
                ForEach(SleepTimer.choices, id: \.self) { c in
                    Button { player.timer = c } label: {
                        if player.timer == c { Label(c.label, systemImage: "checkmark") } else { Text(c.label) }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(player.timer == .off ? "Uyku zamanlayıcısı" : player.timer.label)
                    if let left = player.timerRemaining, player.timer != .off {
                        Text("· \(left.clock)").monospacedDigit().foregroundStyle(Theme.amber)
                    }
                    Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }
                .font(.subheadline)
                .foregroundStyle(Theme.text)
            }
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
    }

    private var ambientRow: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(AmbientKind.allCases) { k in
                    Button { player.ambient.kind = k; if k != .none { player.ambient.resume() } } label: {
                        VStack(spacing: 4) {
                            Image(systemName: k.symbol).font(.system(size: 17))
                            Text(k.label).font(.caption2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(player.ambient.kind == k ? Theme.amber : Theme.dim)
                    }
                    .buttonStyle(.plain)
                }
            }
            if player.ambient.kind != .none {
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill").font(.caption).foregroundStyle(Theme.dim)
                    Slider(value: Binding(get: { Double(player.ambient.level) },
                                          set: { player.ambient.level = Float($0) }), in: 0.02...1)
                        .tint(Theme.dim)
                    Image(systemName: "speaker.wave.2.fill").font(.caption).foregroundStyle(Theme.dim)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
    }
}

/// Hikayenin metni; cihaz sesiyle okunurken o anki paragraf vurgulanır.
struct TextPane: View {
    @EnvironmentObject var player: Player
    let story: Story

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    Text(story.title).font(Theme.serif(24, .semibold)).foregroundStyle(Theme.text)
                        .padding(.top, 8)
                    ForEach(Array(story.paragraphs.enumerated()), id: \.offset) { i, p in
                        Text(p)
                            .font(Theme.serif(18))
                            .lineSpacing(6)
                            .foregroundStyle(current(i) ? Theme.text : Theme.text.opacity(0.55))
                            .id(i)
                    }
                    Color.clear.frame(height: 40)
                }
            }
            .onChange(of: player.paragraph) { _, i in
                guard player.usesDeviceVoice else { return }
                withAnimation(.easeInOut(duration: 0.8)) { proxy.scrollTo(i, anchor: .center) }
            }
        }
    }

    private func current(_ i: Int) -> Bool { !player.usesDeviceVoice || i == player.paragraph }
}

/// Ekranı tamamen karartır; yalnızca çok soluk bir saat kalır. Dokununca geri gelir.
struct NightCurtain: View {
    let close: () -> Void
    @State private var savedBrightness: CGFloat?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                Text(ctx.date, format: .dateTime.hour().minute())
                    .font(Theme.serif(44, .light))
                    .foregroundStyle(Color.white.opacity(0.10))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
        .transition(.opacity)
        .onAppear {
            savedBrightness = UIScreen.main.brightness
            UIScreen.main.brightness = max(0.02, UIScreen.main.brightness * 0.35)
        }
        .onDisappear { if let b = savedBrightness { UIScreen.main.brightness = b } }
    }
}
