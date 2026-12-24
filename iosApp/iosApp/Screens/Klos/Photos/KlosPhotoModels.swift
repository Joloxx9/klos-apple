import CoreGraphics
import Foundation

/// Kłos photo libraries (server `internal/photos`, API v2 `photos` tag).
/// A library of type `photos` holds photos, videos, Live Photos (a still with
/// a paired video) and Motion Photos (a still with an embedded MP4). The
/// asset URLs are signed by the server, so images and players load them
/// without the session's headers.
enum KlosPhotoKind: String, Codable, Hashable, Sendable {
    case photo, video, live, motion
}

enum KlosPhotoFilter: String, CaseIterable, Hashable, Sendable {
    case all = ""
    case photo
    case video
    case motion
}

struct KlosPhotoAsset: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let libraryId: String
    let kind: KlosPhotoKind
    let mime: String
    let fileName: String
    let fileSize: Int64
    let width: Int
    let height: Int
    /// The camera's wall clock, no zone: `2024-07-14T18:32:05`.
    let takenAt: String
    let durationMs: Int
    let albumId: String
    let albumName: String
    @ArtworkURL var thumbnailUrl: String? = nil
    @ArtworkURL var previewUrl: String? = nil
    @ArtworkURL var originalUrl: String? = nil
    @ArtworkURL var videoUrl: String? = nil
    let browserImage: Bool
    let camera: String?
    let exposure: String?
    let fNumber: Double?
    let iso: Int?
    let focalLength: Double?
    let latitude: Double?
    let longitude: Double?

    var moves: Bool { kind == .live || kind == .motion }

    /// takenAt as a date in UTC that carries the wall clock; format it with
    /// a UTC time zone.
    var takenDate: Date? {
        KlosPhotoDates.parser.date(from: takenAt)
    }

    var dayKey: String { String(takenAt.prefix(10)) }

    var aspectRatio: CGFloat {
        guard width > 0, height > 0 else { return 1 }
        return CGFloat(width) / CGFloat(height)
    }
}

struct KlosPhotoTimelinePage: Codable, Sendable {
    let items: [KlosPhotoAsset]
    let nextCursor: String?
}

struct KlosPhotoAlbum: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let count: Int
    let newest: String?
    let oldest: String?
    @ArtworkURL var thumbnailUrl: String? = nil
}

struct KlosPhotoAlbums: Codable, Sendable {
    let name: String
    let albums: [KlosPhotoAlbum]
}

enum KlosPhotoDates {
    static let parser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    static func dayTitle(_ asset: KlosPhotoAsset, locale: Locale) -> String {
        guard let date = asset.takenDate else { return asset.dayKey }
        var style = Date.FormatStyle(date: .complete, time: .omitted, locale: locale)
        style.timeZone = TimeZone(identifier: "UTC") ?? .current
        return date.formatted(style)
    }

    static func full(_ asset: KlosPhotoAsset, locale: Locale) -> String {
        guard let date = asset.takenDate else { return asset.takenAt }
        var style = Date.FormatStyle(date: .long, time: .shortened, locale: locale)
        style.timeZone = TimeZone(identifier: "UTC") ?? .current
        return date.formatted(style)
    }

    static func duration(_ ms: Int) -> String {
        let total = max(0, Int((Double(ms) / 1000).rounded()))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

enum KlosPhotoError: Error {
    case http(Int)
}

/// The photo reads, through the shared session client.
enum KlosPhotoAPI {
    private static func get<T: Decodable>(_ path: String, query: [String: String]) async throws -> T {
        let http = SiloAPI.shared.http
        let response = try await http.requestData(method: "GET", path: path, query: query.filter { !$0.value.isEmpty })
        guard response.statusCode == 200 else { throw KlosPhotoError.http(response.statusCode) }
        return try HTTPClient.makeJSONDecoder(artworkServerURL: response.url).decode(T.self, from: response.data)
    }

    static func timeline(
        libraryId: Int, cursor: String?, album: String?, filter: KlosPhotoFilter, limit: Int = 200
    ) async throws -> KlosPhotoTimelinePage {
        try await get("/api/v2/photos/libraries/\(libraryId)/timeline", query: [
            "cursor": cursor ?? "",
            "album": album ?? "",
            "kind": filter.rawValue,
            "limit": String(limit),
        ])
    }

    static func albums(libraryId: Int, parent: String?) async throws -> KlosPhotoAlbums {
        try await get("/api/v2/photos/libraries/\(libraryId)/albums", query: ["parent": parent ?? ""])
    }
}

/// One timeline (the whole library, or one album) loaded page by page.
@MainActor
@Observable
final class KlosPhotoTimeline {
    let libraryId: Int
    let album: String?
    private(set) var filter: KlosPhotoFilter
    private(set) var assets: [KlosPhotoAsset] = []
    private(set) var isLoading = false
    private(set) var failed = false
    private(set) var loadedOnce = false
    private var nextCursor: String?
    private var generation = 0

    init(libraryId: Int, album: String? = nil, filter: KlosPhotoFilter = .all) {
        self.libraryId = libraryId
        self.album = album
        self.filter = filter
    }

    var hasMore: Bool { !loadedOnce || nextCursor != nil }

    func setFilter(_ filter: KlosPhotoFilter) async {
        guard filter != self.filter else { return }
        self.filter = filter
        await reload()
    }

    func reload() async {
        generation += 1
        assets = []
        nextCursor = nil
        loadedOnce = false
        failed = false
        isLoading = false
        await loadMore()
    }

    func loadMore() async {
        guard !isLoading, hasMore else { return }
        isLoading = true
        let gen = generation
        do {
            let page = try await KlosPhotoAPI.timeline(
                libraryId: libraryId, cursor: nextCursor, album: album, filter: filter
            )
            guard gen == generation else { return }
            // A photo whose date changed between two pages can come twice.
            let known = Set(assets.map(\.id))
            assets.append(contentsOf: page.items.filter { !known.contains($0.id) })
            nextCursor = (page.nextCursor?.isEmpty ?? true) ? nil : page.nextCursor
            loadedOnce = true
            failed = false
        } catch {
            guard gen == generation else { return }
            failed = true
        }
        if gen == generation { isLoading = false }
    }

    /// Assets grouped by day, newest first.
    var days: [(key: String, assets: [KlosPhotoAsset])] {
        var out: [(key: String, assets: [KlosPhotoAsset])] = []
        for asset in assets {
            if let last = out.indices.last, out[last].key == asset.dayKey {
                out[last].assets.append(asset)
            } else {
                out.append((asset.dayKey, [asset]))
            }
        }
        return out
    }
}
