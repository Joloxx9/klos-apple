import Foundation

/// Strings of the Kłos photo library. They are not in the shared Silo
/// catalog; Polish and English follow the app language, every other
/// language reads English.
enum KlosPhotoText: String {
    case photos, albums, all, onlyPhotos, onlyVideos, onlyMotion
    case empty, emptyAlbum, loadError, retry, close, info, playMotion
    case live, motion, details, camera, taken, file, size, dimensions, location, album, items

    func callAsFunction(_ locale: Locale, count: Int? = nil) -> String {
        let polish = locale.language.languageCode == .polish
        var text: String
        switch self {
        case .photos: text = polish ? "Zdjęcia" : "Photos"
        case .albums: text = polish ? "Albumy" : "Albums"
        case .all: text = polish ? "Wszystko" : "All"
        case .onlyPhotos: text = polish ? "Zdjęcia" : "Photos"
        case .onlyVideos: text = polish ? "Filmy" : "Videos"
        case .onlyMotion: text = polish ? "Ruchome" : "Live & Motion"
        case .empty:
            text = polish
                ? "Nie ma jeszcze zdjęć. Dodaj do biblioteki foldery ze zdjęciami i filmami, a potem ją przeskanuj."
                : "No photos yet. Add folders with photos and videos to the library and scan it."
        case .emptyAlbum: text = polish ? "Ten album jest pusty." : "This album is empty."
        case .loadError: text = polish ? "Nie udało się wczytać zdjęć." : "Could not load photos."
        case .retry: text = polish ? "Spróbuj ponownie" : "Try again"
        case .close: text = polish ? "Zamknij" : "Close"
        case .info: text = polish ? "Informacje" : "Info"
        case .playMotion: text = polish ? "Odtwórz ruch" : "Play motion"
        case .live: text = "LIVE"
        case .motion: text = polish ? "RUCH" : "MOTION"
        case .details: text = polish ? "Szczegóły" : "Details"
        case .camera: text = polish ? "Aparat" : "Camera"
        case .taken: text = polish ? "Data wykonania" : "Taken"
        case .file: text = polish ? "Plik" : "File"
        case .size: text = polish ? "Rozmiar" : "Size"
        case .dimensions: text = polish ? "Wymiary" : "Dimensions"
        case .location: text = polish ? "Lokalizacja" : "Location"
        case .album: text = polish ? "Album" : "Album"
        case .items: text = polish ? "%d elem." : "%d items"
        }
        if let count { text = String(format: text, count) }
        return text
    }
}

extension KlosPhotoFilter {
    func title(_ locale: Locale) -> String {
        switch self {
        case .all: return KlosPhotoText.all(locale)
        case .photo: return KlosPhotoText.onlyPhotos(locale)
        case .video: return KlosPhotoText.onlyVideos(locale)
        case .motion: return KlosPhotoText.onlyMotion(locale)
        }
    }
}
