import SwiftUI
import SwiftData
import UIKit
import CoreSpotlight
import LocalAuthentication
import PDFKit
import UniformTypeIdentifiers
import AjandaCore

// MARK: - Klavye

/// Boş bir yere dokununca klavyeyi kapatır. Pencereye tek bir dokunma algılayıcı eklenir;
/// metin alanlarına yapılan dokunuşlar yok sayılır, diğer dokunuşlar engellenmez.
@MainActor
final class KeyboardDismisser: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardDismisser()
    private weak var window: UIWindow?

    func install() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let w = scenes.compactMap({ $0.keyWindow ?? $0.windows.first }).first, w !== window else { return }
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = self
        w.addGestureRecognizer(tap)
        window = w
    }

    @objc private func tapped() {
        window?.endEditing(true)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var v = touch.view
        while let view = v {
            if view is UITextField || view is UITextView || view is UISearchBar { return false }
            v = view.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

enum Keyboard {
    @MainActor
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// Klavyenin üstünde "Bitti" ve kaydırınca klavyenin inmesi. Her NavigationStack kökünde bir kez kullanılır.
struct KeyboardDoneModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Bitti") { Keyboard.dismiss() }.bold()
                }
            }
    }
}

extension View {
    func keyboardDone() -> some View { modifier(KeyboardDoneModifier()) }
}

// MARK: - Spotlight

@MainActor
enum SpotlightIndexer {
    static let itemDomain = "com.hafifdombilimsi.ajan.items"
    static let orgDomain = "com.hafifdombilimsi.ajan.orgs"
    private static let indexedKey = "spotlight.indexed"
    private static var lastRun: Date = .distantPast

    static func reindexIfNeeded(context: ModelContext) {
        guard Date().timeIntervalSince(lastRun) > 300 else { return }
        reindex(context: context)
    }

    static func reindex(context: ModelContext) {
        lastRun = Date()
        let index = CSSearchableIndex.default()
        guard Prefs.spotlightEnabled else {
            removeAll()
            return
        }
        let fromISO = CivilDate.today().adding(days: -365).iso
        let items = ((try? context.fetch(FetchDescriptor<AgendaItem>())) ?? [])
            .filter { $0.dayISO >= fromISO && $0.status != .moved }
        let subs = Dictionary(grouping: (try? context.fetch(FetchDescriptor<SubTask>())) ?? [], by: \.parentUID)
        let ocr = Dictionary(grouping: ((try? context.fetch(FetchDescriptor<TaskAttachment>())) ?? []).filter { !$0.ocrText.isEmpty },
                             by: \.parentUID)
        var searchables: [CSSearchableItem] = []
        for item in items {
            let attr = CSSearchableItemAttributeSet(contentType: .text)
            attr.title = item.title
            attr.contentDescription = [item.day.longTurkish, item.timeText, item.orgShortName,
                                       item.detail.isEmpty ? nil : item.detail].compactMap { $0 }.joined(separator: " · ")
            attr.textContent = ([item.detail, item.contactName, item.address]
                                + (subs[item.uid] ?? []).map(\.title)
                                + (ocr[item.uid] ?? []).map(\.ocrText)).filter { !$0.isEmpty }.joined(separator: "\n")
            attr.keywords = [item.orgShortName, item.contactName.isEmpty ? nil : item.contactName].compactMap { $0 }
            searchables.append(CSSearchableItem(uniqueIdentifier: "item-\(item.uid)", domainIdentifier: itemDomain, attributeSet: attr))
        }
        // Kurum dosyası (gizli notlar hariç)
        let contacts = (try? context.fetch(FetchDescriptor<OrgContact>())) ?? []
        for c in contacts {
            let attr = CSSearchableItemAttributeSet(contentType: .contact)
            attr.title = c.name
            attr.contentDescription = [c.orgShortName, c.role, c.phone].filter { !$0.isEmpty }.joined(separator: " · ")
            attr.keywords = [c.orgShortName]
            searchables.append(CSSearchableItem(uniqueIdentifier: "org-\(c.orgShortName)-c-\(c.uid)", domainIdentifier: orgDomain, attributeSet: attr))
        }
        let assets = (try? context.fetch(FetchDescriptor<OrgAsset>())) ?? []
        for a in assets {
            let attr = CSSearchableItemAttributeSet(contentType: .text)
            attr.title = a.name
            attr.contentDescription = [a.orgShortName, a.identifier, a.detail].filter { !$0.isEmpty }.joined(separator: " · ")
            attr.keywords = [a.orgShortName, a.identifier].filter { !$0.isEmpty }
            searchables.append(CSSearchableItem(uniqueIdentifier: "org-\(a.orgShortName)-a-\(a.uid)", domainIdentifier: orgDomain, attributeSet: attr))
        }
        let sites = (try? context.fetch(FetchDescriptor<OrgSite>())) ?? []
        for s in sites {
            let attr = CSSearchableItemAttributeSet(contentType: .text)
            attr.title = "\(s.orgShortName) · \(s.name)"
            attr.contentDescription = s.address
            searchables.append(CSSearchableItem(uniqueIdentifier: "org-\(s.orgShortName)-s-\(s.uid)", domainIdentifier: orgDomain, attributeSet: attr))
        }

        let current = Set(searchables.map(\.uniqueIdentifier))
        let previous = Set((AppGroup.defaults.string(forKey: indexedKey) ?? "").split(separator: "\n").map(String.init))
        let stale = Array(previous.subtracting(current))
        if !stale.isEmpty { index.deleteSearchableItems(withIdentifiers: stale, completionHandler: nil) }
        index.indexSearchableItems(searchables, completionHandler: nil)
        AppGroup.defaults.set(current.sorted().joined(separator: "\n"), forKey: indexedKey)
    }

    static func removeAll() {
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [itemDomain, orgDomain], completionHandler: nil)
        AppGroup.defaults.removeObject(forKey: indexedKey)
    }
}

// MARK: - Face ID kilidi

@Observable
@MainActor
final class AppLock {
    static let shared = AppLock()
    var isLocked = Prefs.lockEnabled
    private var backgroundedAt: Date?

    func didEnterBackground() {
        if backgroundedAt == nil { backgroundedAt = Date() }
    }

    func didBecomeActive() {
        defer { backgroundedAt = nil }
        guard Prefs.lockEnabled, let t = backgroundedAt else { return }
        if Date().timeIntervalSince(t) >= Double(Prefs.lockGraceMinutes * 60) { isLocked = true }
    }

    func unlock() async {
        if await Self.authenticate(reason: "Ajan'ı açmak için") { isLocked = false }
    }

    /// Face ID, olmazsa iPhone şifresi.
    static func authenticate(reason: String) async -> Bool {
        let ctx = LAContext()
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return true }
        return (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    static var biometryName: String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Şifre"
        }
    }
}

struct LockCover: View {
    let locked: Bool
    let onUnlock: () -> Void

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(Color.accentColor)
                Text("Ajan").font(.title.weight(.bold))
                if locked {
                    Button("\(AppLock.biometryName) ile aç", systemImage: "faceid", action: onUnlock)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}

// MARK: - Otomatik yedek

@MainActor
enum AutoBackup {
    static let keep = 8
    private static var running = false

    static var lastDate: Date? { AppGroup.defaults.object(forKey: SettingsKey.lastAutoBackup) as? Date }

    static func runIfDue(context: ModelContext) {
        guard Prefs.autoBackupEnabled, !running else { return }
        if let last = lastDate, Date().timeIntervalSince(last) < 7 * 86400 { return }
        Task { _ = await backupNow(context: context) }
    }

    /// iCloud Drive > Ajan > Yedekler; iCloud Drive kapalıysa Dosyalar > iPhone'umda > Ajan > Yedekler.
    static func folder() async -> (url: URL, isCloud: Bool) {
        let cloud = await Task.detached { FileManager.default.url(forUbiquityContainerIdentifier: nil) }.value
        if let cloud {
            return (cloud.appending(path: "Documents/Yedekler", directoryHint: .isDirectory), true)
        }
        return (URL.documentsDirectory.appending(path: "Yedekler", directoryHint: .isDirectory), false)
    }

    /// Yedeği yazar; yeri ("iCloud Drive" / "iPhone'umda") döner.
    @discardableResult
    static func backupNow(context: ModelContext) async -> String? {
        guard !running else { return nil }
        running = true
        defer { running = false }
        guard let data = try? AjanBackup.encoded(context: context, includeAttachments: Prefs.autoBackupAttachments) else { return nil }
        let (dir, isCloud) = await folder()
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let stamp = Date().formatted(.iso8601.year().month().day().dateSeparator(.dash))
            try data.write(to: dir.appending(path: "Ajan-\(stamp).json"), options: .atomic)
            let files = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasPrefix("Ajan-") && $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
            for old in files.dropFirst(keep) { try? fm.removeItem(at: old) }
            AppGroup.defaults.set(Date(), forKey: SettingsKey.lastAutoBackup)
            return isCloud ? "iCloud Drive > Ajan > Yedekler" : "Dosyalar > iPhone'umda > Ajan > Yedekler"
        } catch {
            return nil
        }
    }
}

// MARK: - PDF ve CSV raporları

@MainActor
enum ReportPDF {
    struct Table {
        var title: String?
        var columns: [String]
        /// Sütun genişlikleri (oran, toplam 1)
        var widths: [CGFloat]
        var rows: [[String]]
        var footer: [String]? = nil
    }

    nonisolated static let pageSize = CGSize(width: 595, height: 842)
    nonisolated static let margin: CGFloat = 36

    static func make(fileName: String, title: String, subtitle: String, summary: [String] = [],
                     tables: [Table], images: [UIImage] = []) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize))
        let contentWidth = pageSize.width - margin * 2
        let bodyFont = UIFont.systemFont(ofSize: 9)
        let boldFont = UIFont.boldSystemFont(ofSize: 9)
        let gray = UIColor.darkGray

        try renderer.writePDF(to: url) { ctx in
            var y: CGFloat = margin
            var page = 0

            func newPage() {
                ctx.beginPage()
                page += 1
                y = margin
                let foot = "Ajan · \(title) · Sayfa \(page)" as NSString
                foot.draw(at: CGPoint(x: margin, y: pageSize.height - margin + 10),
                          withAttributes: [.font: UIFont.systemFont(ofSize: 7), .foregroundColor: UIColor.gray])
            }

            func draw(_ text: String, font: UIFont, color: UIColor = .black, x: CGFloat, width: CGFloat) -> CGFloat {
                let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let rect = (text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                           options: [.usesLineFragmentOrigin], attributes: attr, context: nil)
                (text as NSString).draw(with: CGRect(x: x, y: y, width: width, height: rect.height),
                                        options: [.usesLineFragmentOrigin], attributes: attr, context: nil)
                return ceil(rect.height)
            }

            func ensure(_ h: CGFloat) {
                if y + h > pageSize.height - margin { newPage() }
            }

            newPage()
            y += draw(title, font: .boldSystemFont(ofSize: 18), x: margin, width: contentWidth) + 4
            y += draw(subtitle, font: .systemFont(ofSize: 11), color: gray, x: margin, width: contentWidth) + 10
            for line in summary {
                ensure(14)
                y += draw(line, font: .systemFont(ofSize: 10), x: margin, width: contentWidth) + 2
            }
            if !summary.isEmpty { y += 8 }

            for table in tables {
                let widths = table.widths.map { $0 * contentWidth }
                func rowHeight(_ cells: [String], font: UIFont) -> CGFloat {
                    zip(cells, widths).map { cell, w in
                        ceil((cell as NSString).boundingRect(with: CGSize(width: w - 6, height: .greatestFiniteMagnitude),
                                                              options: [.usesLineFragmentOrigin], attributes: [.font: font],
                                                              context: nil).height)
                    }.max() ?? 10
                }
                func drawRow(_ cells: [String], font: UIFont, fill: UIColor?) {
                    let h = rowHeight(cells, font: font) + 6
                    ensure(h)
                    if let fill {
                        fill.setFill()
                        UIRectFill(CGRect(x: margin, y: y, width: contentWidth, height: h))
                    }
                    var x = margin
                    let top = y
                    for (cell, w) in zip(cells, widths) {
                        y = top + 3
                        _ = draw(cell, font: font, x: x + 3, width: w - 6)
                        x += w
                    }
                    y = top + h
                    UIColor(white: 0.85, alpha: 1).setFill()
                    UIRectFill(CGRect(x: margin, y: y - 0.5, width: contentWidth, height: 0.5))
                }
                if let t = table.title {
                    ensure(40)
                    y += 6
                    y += draw(t, font: .boldSystemFont(ofSize: 12), x: margin, width: contentWidth) + 4
                }
                drawRow(table.columns, font: boldFont, fill: UIColor(white: 0.93, alpha: 1))
                for (i, row) in table.rows.enumerated() {
                    if y + rowHeight(row, font: bodyFont) + 6 > pageSize.height - margin {
                        newPage()
                        drawRow(table.columns, font: boldFont, fill: UIColor(white: 0.93, alpha: 1))
                    }
                    drawRow(row, font: bodyFont, fill: i % 2 == 1 ? UIColor(white: 0.98, alpha: 1) : nil)
                }
                if let f = table.footer { drawRow(f, font: boldFont, fill: UIColor(white: 0.93, alpha: 1)) }
                y += 10
            }

            if !images.isEmpty {
                newPage()
                y += draw("Ekler", font: .boldSystemFont(ofSize: 12), x: margin, width: contentWidth) + 8
                let cellW = (contentWidth - 12) / 2
                var col = 0
                var rowMax: CGFloat = 0
                for img in images {
                    let ratio = img.size.height / max(img.size.width, 1)
                    let h = min(cellW * ratio, 320)
                    let w = h / max(ratio, 0.01)
                    if col == 0 { ensure(h) }
                    if y + h > pageSize.height - margin { newPage(); col = 0; rowMax = 0 }
                    img.draw(in: CGRect(x: margin + CGFloat(col) * (cellW + 12), y: y, width: min(w, cellW), height: h))
                    rowMax = max(rowMax, h)
                    col += 1
                    if col == 2 { col = 0; y += rowMax + 12; rowMax = 0 }
                }
            }
        }
        return url
    }

    static func csv(fileName: String, header: [String], rows: [[String]]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try CSV.make(header: header, rows: rows).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

extension CivilDate {
    /// "08.12.2026"
    var dotted: String { String(format: "%02d.%02d.%04d", day, month, year) }
}

// MARK: - Ekler

@MainActor
enum AttachmentFactory {
    static let maxBytes = 20 * 1024 * 1024

    static func resized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let side = max(image.size.width, image.size.height)
        guard side > maxSide else { return image }
        let scale = maxSide / side
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    static func image(_ image: UIImage, parentUID: String, parentKind: String = "item", name: String = "Fotoğraf") -> TaskAttachment? {
        guard let data = resized(image, maxSide: 2048).jpegData(compressionQuality: 0.7), data.count <= maxBytes else { return nil }
        let a = TaskAttachment(parentUID: parentUID, parentKind: parentKind,
                               fileName: "\(name) \(Date().formatted(date: .numeric, time: .shortened)).jpg", type: "image", data: data)
        a.thumbnail = resized(image, maxSide: 240).jpegData(compressionQuality: 0.6)
        return a
    }

    static func file(at url: URL, parentUID: String, parentKind: String = "item") -> TaskAttachment? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count <= maxBytes else { return nil }
        let type = UTType(filenameExtension: url.pathExtension)
        let kind = type?.conforms(to: .pdf) == true ? "pdf" : (type?.conforms(to: .image) == true ? "image" : "other")
        let a = TaskAttachment(parentUID: parentUID, parentKind: parentKind, fileName: url.lastPathComponent, type: kind, data: data)
        if kind == "pdf", let doc = PDFDocument(data: data), let page = doc.page(at: 0) {
            a.thumbnail = page.thumbnail(of: CGSize(width: 240, height: 240), for: .mediaBox).jpegData(compressionQuality: 0.6)
            a.ocrText = String((doc.string ?? "").prefix(20_000))
        } else if kind == "image", let img = UIImage(data: data) {
            a.thumbnail = resized(img, maxSide: 240).jpegData(compressionQuality: 0.6)
        }
        return a
    }

    /// Quick Look için geçici dosya.
    static func tempURL(for a: TaskAttachment) -> URL? {
        guard let data = a.data else { return nil }
        let dir = FileManager.default.temporaryDirectory.appending(path: "ekler", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ext = a.typeRaw == "pdf" ? "pdf" : (a.typeRaw == "image" ? "jpg" : (a.fileName as NSString).pathExtension)
        let base = (a.fileName as NSString).deletingPathExtension.replacingOccurrences(of: "/", with: "-")
        let url = dir.appending(path: "\(base).\(ext.isEmpty ? "dat" : ext)")
        try? data.write(to: url, options: .atomic)
        return url
    }
}

// MARK: - Arama, mesaj, harita bağlantıları

enum ContactLinks {
    static func digits(_ phone: String) -> String { phone.filter(\.isNumber) }

    /// WhatsApp için uluslararası biçim: 0532... → 90532...
    static func international(_ phone: String) -> String {
        var d = digits(phone)
        if d.hasPrefix("00") { d.removeFirst(2) }
        if d.hasPrefix("0") { d = "90" + d.dropFirst() }
        if d.count == 10 && d.hasPrefix("5") { d = "90" + d }
        return d
    }

    static func call(_ phone: String) -> URL? { URL(string: "tel:\(digits(phone))") }
    static func sms(_ phone: String) -> URL? { URL(string: "sms:\(digits(phone))") }
    static func whatsapp(_ phone: String) -> URL? { URL(string: "https://wa.me/\(international(phone))") }
    static func mail(_ email: String) -> URL? { URL(string: "mailto:\(email)") }

    static func appleMaps(address: String, lat: Double?, lon: Double?) -> URL? {
        if let lat, let lon { return URL(string: "maps://?daddr=\(lat),\(lon)") }
        let q = address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return URL(string: "maps://?daddr=\(q)")
    }

    static func googleMaps(address: String, lat: Double?, lon: Double?) -> URL? {
        let dest = lat.flatMap { la in lon.map { "\(la),\($0)" } }
            ?? (address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")
        return URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(dest)")
    }
}

/// Kişi / adres düğmeleri (görev satırı, görev ayrıntısı, kurum dosyası).
struct ContactButtons: View {
    var phone: String
    var email: String = ""
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 10) {
            if !phone.isEmpty {
                circle("phone.fill", .green) { go(ContactLinks.call(phone)) }
                circle("message.fill", .blue) { go(ContactLinks.sms(phone)) }
                circle("bubble.left.and.text.bubble.right.fill", Color(hex: "#25D366")) { go(ContactLinks.whatsapp(phone)) }
            }
            if !email.isEmpty {
                circle("envelope.fill", .orange) { go(ContactLinks.mail(email)) }
            }
        }
    }

    private func go(_ url: URL?) { if let url { openURL(url) } }

    private func circle(_ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.15), in: Circle())
                .foregroundStyle(color)
        }
        .buttonStyle(.plain)
    }
}

struct DirectionsMenu: View {
    var address: String
    var lat: Double?
    var lon: Double?
    var title = "Yol tarifi"
    @Environment(\.openURL) private var openURL

    private func go(_ url: URL?) { if let url { openURL(url) } }

    var body: some View {
        Menu {
            Button("Apple Haritalar", systemImage: "map") {
                go(ContactLinks.appleMaps(address: address, lat: lat, lon: lon))
            }
            Button("Google Haritalar", systemImage: "globe") {
                go(ContactLinks.googleMaps(address: address, lat: lat, lon: lon))
            }
        } label: {
            Label(title, systemImage: "arrow.triangle.turn.up.right.diamond.fill")
        }
    }
}
