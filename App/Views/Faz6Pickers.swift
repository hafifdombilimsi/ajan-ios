import SwiftUI
import SwiftData
import UIKit
import Contacts
import ContactsUI
import MapKit
import PhotosUI
import QuickLook
import UniformTypeIdentifiers
import AjandaCore

// MARK: - Rehberden kişi seçimi (izin istemez)

struct PickedContact {
    var name: String
    var phones: [String]
    var emails: [String]
    var birthday: DateComponents?
}

@MainActor
enum ContactPickerPresenter {
    private static var delegate: ContactPickerDelegate?

    static func present(onPick: @escaping (PickedContact) -> Void) {
        guard let top = topViewController() else { return }
        let picker = CNContactPickerViewController()
        let d = ContactPickerDelegate(onPick: onPick)
        delegate = d
        picker.delegate = d
        top.present(picker, animated: true)
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.compactMap { $0.keyWindow ?? $0.windows.first }.first?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

final class ContactPickerDelegate: NSObject, CNContactPickerDelegate {
    let onPick: (PickedContact) -> Void

    init(onPick: @escaping (PickedContact) -> Void) {
        self.onPick = onPick
    }

    func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
        onPick(PickedContact(name: name.isEmpty ? contact.organizationName : name,
                             phones: contact.phoneNumbers.map { $0.value.stringValue },
                             emails: contact.emailAddresses.map { String($0.value) },
                             birthday: contact.birthday))
    }
}

// MARK: - Kamera

struct CameraPicker: UIViewControllerRepresentable {
    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    let onImage: (UIImage) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let vc = UIImagePickerController()
        vc.sourceType = .camera
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onImage: onImage, onCancel: onCancel) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onImage: (UIImage) -> Void
        let onCancel: () -> Void

        init(onImage: @escaping (UIImage) -> Void, onCancel: @escaping () -> Void) {
            self.onImage = onImage
            self.onCancel = onCancel
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { onImage(img) } else { onCancel() }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
        }
    }
}

// MARK: - Adres önerisi (konum izni istemez)

@Observable
@MainActor
final class AddressCompleter: NSObject {
    var results: [String] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
        completer.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 39.0, longitude: 35.0),
                                              span: MKCoordinateSpan(latitudeDelta: 12, longitudeDelta: 20))
    }

    func update(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.count < 3 { results = []; return }
        completer.queryFragment = q
    }
}

extension AddressCompleter: @preconcurrency MKLocalSearchCompleterDelegate {
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = completer.results.prefix(5).map { [$0.title, $0.subtitle].filter { !$0.isEmpty }.joined(separator: ", ") }
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        results = []
    }
}

/// Adres alanı: yazarken öneri, yol tarifi.
struct AddressField: View {
    @Binding var address: String
    var lat: Double? = nil
    var lon: Double? = nil
    @State private var completer = AddressCompleter()
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Adres", text: $address, axis: .vertical)
            .lineLimit(1...3)
            .textContentType(.fullStreetAddress)
            .focused($focused)
            .onChange(of: address) { _, v in if focused { completer.update(v) } }
        if !completer.results.isEmpty {
            ForEach(completer.results, id: \.self) { r in
                Button {
                    address = r
                    completer.results = []
                    focused = false
                } label: {
                    Label(r, systemImage: "mappin.and.ellipse").font(.subheadline).foregroundStyle(.primary)
                }
            }
        }
        if !address.trimmingCharacters(in: .whitespaces).isEmpty {
            DirectionsMenu(address: address, lat: lat, lon: lon)
        }
    }
}

// MARK: - Ekler bölümü

/// Görev / iş kaydı / masraf ekleri: fotoğraf, kamera, tarama, dosya. Dokununca Quick Look.
struct AttachmentsSection: View {
    let parentUID: String
    var parentKind = "item"
    var title = "Ekler"
    @Environment(\.modelContext) private var context
    @Query private var attachments: [TaskAttachment]
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showingCamera = false
    @State private var showingScanner = false
    @State private var importing = false
    @State private var previewURL: URL?
    @State private var message: String?

    init(parentUID: String, parentKind: String = "item", title: String = "Ekler") {
        self.parentUID = parentUID
        self.parentKind = parentKind
        self.title = title
        let uid = parentUID
        _attachments = Query(filter: #Predicate<TaskAttachment> { $0.parentUID == uid }, sort: [SortDescriptor(\.createdAt)])
    }

    var body: some View {
        Section {
            ForEach(attachments) { a in
                Button { previewURL = AttachmentFactory.tempURL(for: a) } label: { AttachmentRow(attachment: a) }
                    .buttonStyle(.plain)
            }
            .onDelete { idx in idx.map { attachments[$0] }.forEach { context.delete($0) } }
            Menu {
                PhotosPicker(selection: $photoItems, maxSelectionCount: 6, matching: .images) {
                    Label("Fotoğraflardan seç", systemImage: "photo.on.rectangle")
                }
                if CameraPicker.isAvailable {
                    Button("Fotoğraf çek", systemImage: "camera") { showingCamera = true }
                }
                if DocumentScanner.isSupported {
                    Button("Belge tara", systemImage: "doc.viewfinder") { showingScanner = true }
                }
                Button("Dosyalardan seç", systemImage: "folder") { importing = true }
            } label: {
                Label("Ek ekle", systemImage: "paperclip")
            }
        } header: {
            Text(title)
        } footer: {
            if let message { Text(message).foregroundStyle(.orange) }
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        add(AttachmentFactory.image(img, parentUID: parentUID, parentKind: parentKind))
                    }
                }
                photoItems = []
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker { img in
                showingCamera = false
                add(AttachmentFactory.image(img, parentUID: parentUID, parentKind: parentKind))
            } onCancel: {
                showingCamera = false
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showingScanner) {
            DocumentScanner { images in
                showingScanner = false
                Task { await addScans(images) }
            } onCancel: {
                showingScanner = false
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image, .data], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                for url in urls { add(AttachmentFactory.file(at: url, parentUID: parentUID, parentKind: parentKind)) }
            }
        }
        .quickLookPreview($previewURL)
    }

    private func add(_ a: TaskAttachment?) {
        guard let a else {
            message = "Dosya eklenemedi (en fazla 20 MB)."
            return
        }
        message = nil
        context.insert(a)
        try? context.save()
    }

    private func addScans(_ images: [UIImage]) async {
        for img in images {
            let text = await TextRecognizer.recognize(img, customWords: [])
            if let a = AttachmentFactory.image(img, parentUID: parentUID, parentKind: parentKind, name: "Tarama") {
                a.ocrText = text
                add(a)
            }
        }
    }
}

struct AttachmentRow: View {
    let attachment: TaskAttachment

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let d = attachment.thumbnail, let img = UIImage(data: d) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Image(systemName: attachment.typeRaw == "pdf" ? "doc.richtext" : "doc")
                        .font(.title2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.fileName).lineLimit(1)
                Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.byteCount), countStyle: .file)
                     + (attachment.ocrText.isEmpty ? "" : " · metin aranabilir"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Kişi bölümü

struct ContactSection: View {
    @Binding var name: String
    @Binding var phone: String
    @Binding var email: String
    var orgContacts: [OrgContact] = []

    var body: some View {
        Section("Kişi") {
            TextField("Ad", text: $name).textContentType(.name)
            TextField("Telefon", text: $phone).keyboardType(.phonePad).textContentType(.telephoneNumber)
            TextField("E-posta", text: $email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
            HStack {
                Button("Rehberden seç", systemImage: "person.crop.circle.badge.plus") {
                    ContactPickerPresenter.present { c in
                        name = c.name
                        phone = c.phones.first ?? ""
                        email = c.emails.first ?? ""
                    }
                }
                .buttonStyle(.borderless)
                if !orgContacts.isEmpty {
                    Spacer()
                    Menu("Muhataplar", systemImage: "person.2") {
                        ForEach(orgContacts) { c in
                            Button(c.role.isEmpty ? c.name : "\(c.name) · \(c.role)") {
                                name = c.name
                                phone = c.phone
                                email = c.email
                            }
                        }
                    }
                }
            }
            if !phone.isEmpty || !email.isEmpty {
                ContactButtons(phone: phone, email: email)
            }
        }
    }
}
