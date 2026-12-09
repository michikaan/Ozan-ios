import Foundation

struct Story: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let genre: String
    let mood: String
    let source: String
    let minutes: Int
    let audio: String?
    var audioBytes: Int? = nil
    var added: String? = nil
    let sections: [[String]]

    /// Paragrafların tamamı, sırasıyla. Okuma ekranı ve cihaz sesi bunu kullanır.
    var paragraphs: [String] { sections.flatMap { $0 } }

    var genres: [String] {
        genre.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Çevrimiçi katalogdan gelen bir ses dosyası mı (uygulamaya gömülü değil)?
    var isRemoteAudio: Bool { audio?.hasPrefix("audio/") == true }

    /// Telefonda çalınmaya hazır ses dosyası: indirilmişse önbellekten, değilse uygulamanın içinden.
    var localAudioURL: URL? {
        guard let audio else { return nil }
        if isRemoteAudio {
            let f = Library.audioDir.appendingPathComponent((audio as NSString).lastPathComponent)
            return FileManager.default.fileExists(atPath: f.path) ? f : nil
        }
        return Bundle.main.url(forResource: audio, withExtension: nil, subdirectory: "Audio")
            ?? Bundle.main.url(forResource: audio, withExtension: nil)
    }

    var needsDownload: Bool { isRemoteAudio && localAudioURL == nil }

    /// Son 10 gün içinde eklendiyse "Yeni".
    var isNew: Bool {
        guard let added, let d = Story.day.date(from: added) else { return false }
        return Date().timeIntervalSince(d) < 10 * 86_400
    }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

private struct Catalog: Codable {
    var updated: String?
    var stories: [Story]
}

/// Hikaye kataloğu: uygulamaya gömülü hikayeler + internetten (GitHub Pages) gelenler.
/// Yeni hikayeler için uygulamayı güncellemek gerekmez; katalog her açılışta yenilenir,
/// sesler arka planda indirilip telefonda saklanır, gece internetsiz çalınır.
@MainActor
final class Library: ObservableObject {
    nonisolated static let remoteBase = URL(string: "https://michikaan.github.io/Ozan-ios/")!

    nonisolated static let storeDir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ozan", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    nonisolated static let audioDir: URL = {
        let d = storeDir.appendingPathComponent("audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        // Sesler iCloud yedeğine girmesin; gerekirse yeniden indirilir.
        var u = d
        var v = URLResourceValues(); v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
        return d
    }()
    private static var cacheFile: URL { storeDir.appendingPathComponent("catalog.json") }

    @Published private(set) var stories: [Story] = []
    @Published private(set) var refreshing = false
    @Published private(set) var lastUpdate: Date?
    @Published private(set) var offline = false
    /// İndirilmekte olan hikayeler (id).
    @Published private(set) var downloading: Set<String> = []

    private var bundled: [Story] = []
    private var remote: [Story] = []
    private var downloadQueue: Task<Void, Never>?

    init() {
        if let url = Bundle.main.url(forResource: "library", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let c = try? JSONDecoder().decode(Catalog.self, from: data) {
            bundled = c.stories
        }
        if let data = try? Data(contentsOf: Self.cacheFile),
           let c = try? JSONDecoder().decode(Catalog.self, from: data) {
            remote = c.stories
            lastUpdate = (try? Self.cacheFile.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        }
        merge()
    }

    var allGenres: [String] {
        var seen = Set<String>(), out: [String] = []
        for g in stories.flatMap(\.genres) where seen.insert(g).inserted { out.append(g) }
        return out
    }

    func story(id: String) -> Story? { stories.first { $0.id == id } }

    private func merge() {
        var byId: [String: Story] = [:]
        var order: [String] = []
        for s in bundled + remote {
            if byId[s.id] == nil { order.append(s.id) }
            // Çevrimiçi sürüm gömülü olanın yerine geçer; ama gömülü ses varken sessiz bir kopya onu silmesin.
            if let existing = byId[s.id], s.audio == nil, existing.localAudioURL != nil { continue }
            byId[s.id] = s
        }
        let list = order.compactMap { byId[$0] }
        // Yeniler üstte, gerisi katalog sırasında.
        stories = list.enumerated().sorted { a, b in
            let (da, db) = (a.element.added ?? "", b.element.added ?? "")
            return da != db ? da > db : a.offset < b.offset
        }.map(\.element)
    }

    // MARK: - Çevrimiçi katalog

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        var req = URLRequest(url: Self.remoteBase.appendingPathComponent("library.json"))
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 20
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let c = try JSONDecoder().decode(Catalog.self, from: data)
            try? data.write(to: Self.cacheFile, options: .atomic)
            remote = c.stories
            lastUpdate = Date()
            offline = false
            merge()
            cleanup()
            downloadMissing()
        } catch {
            offline = true
        }
    }

    // MARK: - Sesler

    /// Eksik sesleri sırayla, arka planda indirir.
    func downloadMissing() {
        guard downloadQueue == nil else { return }
        downloadQueue = Task { [weak self] in
            while let self, let next = self.stories.first(where: { $0.needsDownload && !self.downloading.contains($0.id) }) {
                let ok = await self.download(next)
                if !ok { break }
            }
            self?.downloadQueue = nil
        }
    }

    /// Bir hikayenin sesini hemen indirir (dinlemek için açıldığında). Başarılıysa true.
    @discardableResult
    func ensureAudio(_ s: Story) async -> Bool {
        guard s.needsDownload else { return true }
        if downloading.contains(s.id) {
            while downloading.contains(s.id) { try? await Task.sleep(nanoseconds: 300_000_000) }
            return !s.needsDownload
        }
        return await download(s)
    }

    private func download(_ s: Story) async -> Bool {
        guard let audio = s.audio, s.isRemoteAudio else { return true }
        downloading.insert(s.id)
        defer { downloading.remove(s.id) }
        let dest = Self.audioDir.appendingPathComponent((audio as NSString).lastPathComponent)
        do {
            let (tmp, resp) = try await URLSession.shared.download(from: Self.remoteBase.appendingPathComponent(audio))
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            objectWillChange.send()
            return true
        } catch {
            return false
        }
    }

    /// Katalogda artık olmayan (eski sürüm ya da silinmiş) ses dosyalarını siler.
    private func cleanup() {
        let keep = Set(stories.compactMap { $0.audio.map { ($0 as NSString).lastPathComponent } })
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Self.audioDir.path)) ?? []
        for f in files where !keep.contains(f) {
            try? FileManager.default.removeItem(at: Self.audioDir.appendingPathComponent(f))
        }
    }
}
