import Foundation

/// Who of the cast is on screen in one file, and when. Only a Kłos server
/// that analysed the file (`internal/onscreen`) has it; any other answers 404.
struct KlosOnScreen: Decodable, Sendable {
    struct Person: Decodable, Hashable, Sendable {
        let id: String?
        let name: String
        let character: String?
        @ArtworkURL var photoUrl: String? = nil
    }

    /// `people` are positions in `KlosOnScreen.people`; times are seconds
    /// from the start of the file.
    struct Segment: Decodable, Sendable {
        let start: Double
        let end: Double
        let people: [Int]
    }

    let people: [Person]
    let segments: [Segment]

    func people(at seconds: Double) -> [Person] {
        guard let segment = segments.first(where: { seconds >= $0.start && seconds < $0.end }) else { return [] }
        return segment.people.compactMap { people.indices.contains($0) ? people[$0] : nil }
    }

    /// Nil when there is nothing to show, whatever the reason.
    static func read(_ target: KlosOnScreenTarget) async -> KlosOnScreen? {
        guard let id = CatalogPathSegment.encode(target.contentId),
              let response = try? await SiloAPI.shared.http.requestData(
                  method: "GET", path: "/api/v2/watch/\(id)/onscreen", query: ["file_id": String(target.fileId)],
                  quietStatuses: [404]
              ),
              response.statusCode == 200 else { return nil }
        return try? HTTPClient.makeJSONDecoder(artworkServerURL: response.url).decode(KlosOnScreen.self, from: response.data)
    }
}

/// The server file a player shows people for.
struct KlosOnScreenTarget: Hashable, Sendable {
    let contentId: String
    let fileId: Int
}
