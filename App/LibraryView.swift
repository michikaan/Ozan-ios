import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @State private var genre: String? = nil
    @State private var showPlayer = false
    @State private var preparing: String? = nil

    private var filtered: [Story] {
        guard let genre else { return library.stories }
        return library.stories.filter { $0.genres.contains(genre) }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.background
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if let s = resumeStory { resumeCard(s) }
                    genreChips
                    LazyVStack(spacing: 12) {
                        ForEach(filtered) { s in
                            Button { open(s) } label: {
                                StoryRow(story: s, active: player.story?.id == s.id,
                                         downloading: library.downloading.contains(s.id))
                            }
                                .buttonStyle(.plain)
                        }
                    }
                    if library.stories.isEmpty {
                        Text("Henüz hikaye yok.").foregroundStyle(Theme.dim)
                    }
                    statusLine
                    Color.clear.frame(height: player.story == nil ? 20 : 96)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
            }
            .refreshable { await library.refresh() }
            if player.story != nil {
                MiniPlayer { showPlayer = true }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay {
            if preparing != nil {
                VStack(spacing: 12) {
                    ProgressView().tint(Theme.amber)
                    Text("Ses hazırlanıyor…").font(Theme.serif(16)).foregroundStyle(Theme.text)
                }
                .padding(28)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: player.story?.id)
        .fullScreenCover(isPresented: $showPlayer) { PlayerView().environmentObject(player) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Ozan")
                .font(Theme.serif(40, .semibold))
                .foregroundStyle(Theme.text)
            Text(greeting)
                .font(Theme.serif(17))
                .foregroundStyle(Theme.dim)
        }
        .padding(.top, 8)
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 5..<12: return "Günaydın. Akşamı bekleyen hikayeler burada."
        case 12..<18: return "Biraz dinlenmek ister misin?"
        case 18..<22: return "İyi akşamlar. Bu gece ne dinlemek istersin?"
        default: return "Işıkları kapat. Bir hikaye anlatayım."
        }
    }

    private var resumeStory: Story? {
        guard player.story == nil,
              let id = UserDefaults.standard.string(forKey: "lastStory"),
              let s = library.story(id: id) else { return nil }
        let pos = UserDefaults.standard.double(forKey: "pos.\(s.id)")
        let para = UserDefaults.standard.integer(forKey: "para.\(s.id)")
        return (pos > 5 || para > 0) ? s : nil
    }

    private func resumeCard(_ s: Story) -> some View {
        Button { open(s) } label: {
            HStack(spacing: 14) {
                Image(systemName: "play.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.bgTop)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Theme.amber))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Kaldığın yerden").font(.caption).foregroundStyle(Theme.amber)
                    Text(s.title).font(Theme.serif(18, .medium)).foregroundStyle(Theme.text)
                }
                Spacer()
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18).fill(Theme.amber.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.amber.opacity(0.25)))
        }
        .buttonStyle(.plain)
    }

    private var genreChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Hepsi", selected: genre == nil) { genre = nil }
                ForEach(library.allGenres, id: \.self) { g in
                    chip(g, selected: genre == g) { genre = (genre == g ? nil : g) }
                }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(selected ? Theme.bgTop : Theme.text)
                .background(Capsule().fill(selected ? Theme.amber : Theme.card))
                .overlay(Capsule().stroke(selected ? .clear : Theme.cardStroke))
        }
        .buttonStyle(.plain)
    }

    private var statusLine: some View {
        HStack(spacing: 6) {
            if library.refreshing {
                ProgressView().controlSize(.mini)
                Text("Yeni hikayelere bakılıyor…")
            } else if library.offline {
                Image(systemName: "wifi.slash")
                Text("Çevrimdışı · indirilmiş hikayeler dinlenebilir")
            } else if let d = library.lastUpdate {
                Text("\(library.stories.count) hikaye · güncellendi \(d.formatted(.relative(presentation: .named)))")
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.dim.opacity(0.8))
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private func open(_ s: Story) {
        if s.needsDownload {
            preparing = s.id
            Task {
                await library.ensureAudio(s)
                preparing = nil
                player.open(library.story(id: s.id) ?? s)
                showPlayer = true
            }
        } else {
            player.open(s)
            showPlayer = true
        }
    }
}

struct StoryRow: View {
    let story: Story
    let active: Bool
    var downloading = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: Theme.symbol(for: story.genre))
                .font(.system(size: 20))
                .foregroundStyle(Theme.amber)
                .frame(width: 48, height: 48)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.amber.opacity(0.10)))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(story.title)
                        .font(Theme.serif(18, .medium))
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.leading)
                    if story.isNew {
                        Text("YENİ").font(.system(size: 9, weight: .bold)).tracking(0.8)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .foregroundStyle(Theme.bgTop)
                            .background(Capsule().fill(Theme.amber))
                    }
                }
                Text([story.genre, story.mood].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(story.minutes) dk").font(.footnote.monospacedDigit()).foregroundStyle(Theme.dim)
                if active {
                    Image(systemName: "waveform").font(.caption).foregroundStyle(Theme.amber)
                } else if downloading {
                    ProgressView().controlSize(.mini)
                } else if story.needsDownload {
                    Image(systemName: "icloud.and.arrow.down").font(.caption2).foregroundStyle(Theme.dim.opacity(0.7))
                } else if story.audio == nil {
                    Image(systemName: "iphone").font(.caption2).foregroundStyle(Theme.dim.opacity(0.7))
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(active ? Theme.amber.opacity(0.4) : Theme.cardStroke))
    }
}

struct MiniPlayer: View {
    @EnvironmentObject var player: Player
    let expand: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: expand) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().stroke(Theme.dim.opacity(0.25), lineWidth: 3)
                        Circle().trim(from: 0, to: player.progress)
                            .stroke(Theme.amber, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.story?.title ?? "")
                            .font(Theme.serif(16, .medium)).foregroundStyle(Theme.text).lineLimit(1)
                        if let left = player.timerRemaining, player.timer != .off {
                            Text("Uyku: \(left.clock)").font(.caption2).foregroundStyle(Theme.amber)
                        } else {
                            Text(player.story?.genre ?? "").font(.caption2).foregroundStyle(Theme.dim)
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.text)
                    .frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.cardStroke))
    }
}
