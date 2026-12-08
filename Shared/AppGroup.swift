import Foundation

/// Uygulama ile widget'ın ortak veri alanı.
enum AppGroup {
    static let identifier = "group.com.hafifdombilimsi.ajan"

    static var containerURL: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
            ?? FileManager.default.temporaryDirectory
    }
}
