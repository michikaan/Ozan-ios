import Foundation

struct Story: Identifiable, Decodable, Hashable {
    let id: String
    let title: String
    let genre: String
    let mood: String
    let source: String
    let minutes: Int
    let audio: String?
    let sections: [[String]]

    /// Paragrafların tamamı, sırasıyla. Okuma ekranı ve cihaz sesi bunu kullanır.
    var paragraphs: [String] { sections.flatMap { $0 } }

    var audioURL: URL? {
        guard let audio else { return nil }
        return Bundle.main.url(forResource: audio, withExtension: nil, subdirectory: "Audio")
            ?? Bundle.main.url(forResource: audio, withExtension: nil)
    }

    var genres: [String] {
        genre.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

@MainActor
final class Library: ObservableObject {
    @Published private(set) var stories: [Story] = []

    init() {
        guard let url = Bundle.main.url(forResource: "library", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return }
        struct File: Decodable { let stories: [Story] }
        stories = (try? JSONDecoder().decode(File.self, from: data).stories) ?? []
    }

    var allGenres: [String] {
        var seen = Set<String>(), out: [String] = []
        for g in stories.flatMap(\.genres) where seen.insert(g).inserted { out.append(g) }
        return out
    }

    func story(id: String) -> Story? { stories.first { $0.id == id } }
}
