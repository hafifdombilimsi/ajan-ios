import Foundation
import SwiftData
import WidgetKit

/// Uygulama, widget ve kısayolların ortak veri alanı.
enum AppGroup {
    static let identifier = "group.com.hafifdombilimsi.ajan"

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    /// Ortak ayarlar. App Group yoksa standart ayarlara düşer.
    nonisolated(unsafe) static let defaults: UserDefaults = UserDefaults(suiteName: identifier) ?? .standard

    /// Uygulamada bir şey değişince widget'ları yenile.
    static func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Paylaşılan SwiftData deposu.
enum AjanStore {
    static let shared: ModelContainer = make()

    private static var isApp: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    static let cloudContainer = "iCloud.com.hafifdombilimsi.ajan"

    /// Uygulama iCloud (CloudKit özel veritabanı) ile eşitler; widget aynı depoyu yerelde okur/yazar,
    /// değişikliklerini uygulama bir sonraki açılışta iCloud'a gönderir.
    static func make() -> ModelContainer {
        let schema = Schema(AjanSchema.models)
        let cloud: ModelConfiguration.CloudKitDatabase = isApp ? .private(cloudContainer) : .none
        func config(_ db: ModelConfiguration.CloudKitDatabase) -> ModelConfiguration {
            if let group = AppGroup.containerURL {
                if isApp { migrateFromSandbox(to: group) }
                return ModelConfiguration(schema: schema, groupContainer: .identifier(AppGroup.identifier),
                                          cloudKitDatabase: db)
            }
            return ModelConfiguration(schema: schema, cloudKitDatabase: db)
        }
        if let container = try? ModelContainer(for: schema, configurations: config(cloud)) {
            return container
        }
        do {
            // iCloud kullanılamıyorsa yerel depoyla devam
            return try ModelContainer(for: schema, configurations: config(.none))
        } catch {
            fatalError("Veri deposu açılamadı: \(error)")
        }
    }

    /// Faz 1 sürümündeki (uygulama içi) depoyu ve ayarları bir kez ortak alana taşır.
    private static func migrateFromSandbox(to group: URL) {
        let fm = FileManager.default
        let oldDir = URL.applicationSupportDirectory
        let newDir = group.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        let oldStore = oldDir.appending(path: "default.store")
        let newStore = newDir.appending(path: "default.store")
        if fm.fileExists(atPath: oldStore.path()), !fm.fileExists(atPath: newStore.path()) {
            try? fm.createDirectory(at: newDir, withIntermediateDirectories: true)
            for suffix in ["", "-wal", "-shm"] {
                let src = oldDir.appending(path: "default.store" + suffix)
                if fm.fileExists(atPath: src.path()) {
                    try? fm.copyItem(at: src, to: newDir.appending(path: "default.store" + suffix))
                }
            }
        }
        let standard = UserDefaults.standard
        let keys = [SettingsKey.leaveOpeningBalance, SettingsKey.leaveOpeningDate, SettingsKey.leaveAnnualDays,
                    SettingsKey.disabledHolidayCategories, SettingsKey.didSeedOrganizations]
        for key in keys where AppGroup.defaults.object(forKey: key) == nil {
            if let v = standard.object(forKey: key) { AppGroup.defaults.set(v, forKey: key) }
        }
    }
}
