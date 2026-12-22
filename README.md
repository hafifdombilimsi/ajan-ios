# Ajan

Kişisel, sadece iOS için, tamamen native bir ajanda uygulaması. Fiziksel ajandanın yerini almaz, onu tamamlar: widget'lar, hızlı yakalama, izin takibi ve Türkiye'ye özel tatil takvimi.

- **Dil ve arayüz:** Swift 6, SwiftUI, iOS 26+ (Liquid Glass)
- **Veri:** SwiftData + iCloud (Faz 2)
- **Widget:** WidgetKit + App Intents
- **Build:** Windows'ta yazılır, GitHub Actions macOS runner'ında derlenir, TestFlight ile iPhone'a gelir

Yol haritası ve kararlar: proje belgesinde (Ajanda iOS Uygulaması: Plan ve Yol Haritası).

## Yapı

| Klasör | İçerik |
| --- | --- |
| `Packages/AjandaCore` | Saf Swift: takvim günü, hafta sonu, Türkiye tatil motoru, izin hesabı, kurum etiketleri, hızlı giriş. Linux/Windows'ta da test edilir. |
| `App` | iOS uygulaması (SwiftUI) |
| `Widgets` | WidgetKit eklentisi |
| `Share` | Paylaş menüsü eklentisi: seçilen metinden görev |
| `Shared` | Uygulama ve widget'ın ortak görünümleri |
| `project.yml` | XcodeGen proje tanımı (`.xcodeproj` repoda tutulmaz) |
| `.github/workflows` | CI: Linux'ta core testleri, macOS'ta derleme ve TestFlight |

## Çalıştırma

- **Core testleri (Windows/Linux/macOS):** `cd Packages/AjandaCore && swift test`
- **iOS derlemesi:** her push'ta GitHub Actions otomatik yapar.
- **TestFlight:** `main` dalına her push'ta, Apple anahtarları eklendiyse otomatik. Kurulum için [KURULUM.md](KURULUM.md).

## Tatil verisi

Sabit resmi tatiller kodda kuralla üretilir. Dini bayramlar ve günler `Packages/AjandaCore/Sources/AjandaCore/Resources/holidays-tr.json` dosyasından gelir (Diyanet takvimi). Dosyanın kapsamadığı yıllarda bayramlar Hicri takvimle tahmin edilir ve "tahmini" olarak işaretlenir.
