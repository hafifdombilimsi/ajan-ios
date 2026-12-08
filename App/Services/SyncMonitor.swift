import Foundation
import CoreData
import CloudKit
import Observation

/// iCloud eşitlemesinin son durumunu izler (Ayarlar'da gösterilir).
@Observable
@MainActor
final class SyncMonitor {
    static let shared = SyncMonitor()

    var lastSuccess: Date?
    var lastError: String?
    var inProgress = false
    /// iCloud'dan her başarılı içe aktarmada artar (bakım işini tetikler)
    var importCount = 0
    var accountStatus: String = "Kontrol ediliyor…"

    private var observer: NSObjectProtocol?

    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
            let ended = event.endDate
            let ok = event.succeeded
            let isImport = event.type == .import
            let message = event.error.map { ($0 as NSError).localizedDescription }
            MainActor.assumeIsolated {
                if ended == nil {
                    self.inProgress = true
                } else {
                    self.inProgress = false
                    if ok {
                        self.lastSuccess = ended
                        self.lastError = nil
                        // Başka cihazdan veri geldi: tekrarlar, bildirimler ve widget'lar güncellensin
                        if isImport { self.importCount += 1 }
                    } else if let message {
                        self.lastError = message
                    }
                }
            }
        }
        Task { await refreshAccount() }
    }

    func refreshAccount() async {
        let status = try? await CKContainer(identifier: AjanStore.cloudContainer).accountStatus()
        accountStatus = switch status {
        case .available: "iCloud hesabı bağlı"
        case .noAccount: "Cihazda iCloud hesabı yok"
        case .restricted: "iCloud kısıtlı"
        case .temporarilyUnavailable: "iCloud geçici olarak kullanılamıyor"
        default: "iCloud durumu bilinmiyor"
        }
    }
}
