# Kurulum: Selim'in yapacakları (bir kerelik, ~10 dakika)

Şifre hiçbir yerde gerekmez. Bu adımlar bittiğinde `main` dalına gelen her değişiklik otomatik olarak TestFlight'a gider.

## 1. App Store Connect API anahtarı

1. https://appstoreconnect.apple.com → **Users and Access** → **Integrations** sekmesi → **App Store Connect API**.
2. (İlk kez ise) "Request Access" ile erişimi aç.
3. **Team Keys** altında **+** → Ad: `Ajan CI`, Erişim: **Admin** → **Generate**.
   - Admin gerekli: CI, sertifika ve bundle ID'leri bu anahtarla kendisi oluşturuyor.
4. **Download API Key** ile `AuthKey_XXXXXXXXXX.p8` dosyasını indir. **Sadece bir kez indirilebilir**, kaybetme.
5. Sayfadaki **Key ID** ve tablonun üstündeki **Issuer ID** değerlerini not al.

## 2. Team ID

https://developer.apple.com/account → **Membership details** → **Team ID** (10 karakter).

## 3. GitHub Secrets

Repo → **Settings** → **Secrets and variables** → **Actions** → **New repository secret**. Dört secret:

| Ad | Değer |
| --- | --- |
| `APPLE_TEAM_ID` | Team ID |
| `ASC_KEY_ID` | Key ID |
| `ASC_ISSUER_ID` | Issuer ID |
| `ASC_KEY_P8` | `.p8` dosyasını Not Defteri ile aç, **tüm içeriğini** (BEGIN/END satırları dahil) yapıştır |

Secrets şifreli saklanır; açık repoda bile kimse göremez, loglarda da gizlenir.

## 4. İlk TestFlight çalışması

1. Repo → **Actions** → **iOS** → **Run workflow** (main). İlk çalışma bundle ID'leri (`com.hafifdombilimsi.ajan`, `...ajan.widgets`) ve App Group'u Apple hesabına otomatik kaydeder. Uygulama kaydı henüz olmadığı için **yükleme adımı bu ilk seferde hata verebilir, normal.**
2. https://appstoreconnect.apple.com → **Apps** → **+** → **New App**:
   - Platform: iOS, Ad: **Ajan** (alınmışsa "Ajan Ajanda"), Dil: Türkçe
   - Bundle ID: listeden `com.hafifdombilimsi.ajan`
   - SKU: `ajan-ios`
3. Workflow'u tekrar çalıştır. Birkaç dakika sonra build App Store Connect'te **TestFlight** sekmesinde görünür.
4. TestFlight → **Internal Testing** → **+** grup oluştur, kendini ekle.
5. iPhone'a App Store'dan **TestFlight** uygulamasını kur, aynı Apple ID ile giriş yap, **Ajan**'ı yükle.

Bundan sonra her yeni sürüm TestFlight'ta kendiliğinden görünür.

## Sürüm 0.8.0 öncesi (bir kez, birleştirmeden önce)

Paylaş menüsü Apple hesabında yeni bir kimlik ister. Bu adım atlanırsa TestFlight derlemesi "profilinde App Group yok" hatasıyla durur.

1. https://developer.apple.com/account/resources/identifiers/list → **+** → **App IDs** → **App** → Continue.
2. Description: `Ajan Share`, Bundle ID: **Explicit**, `com.hafifdombilimsi.ajan.share`.
3. Listeden **App Groups**'u işaretle, yanındaki **Configure** ile `group.com.hafifdombilimsi.ajan`'ı seç → Continue → Register.
4. https://icloud.developer.apple.com → **CloudKit Database** → `iCloud.com.hafifdombilimsi.ajan` → **Deploy Schema Changes** → canlıya al. Beklenen eklemeler: `CD_AgendaItem` içinde `CD_waitingSinceISO`; `CD_OrgAsset` içinde `CD_warrantyEndISO`, `CD_maintenanceEndISO`, `CD_expiryReminders` (ve `_ckAsset` eşleri).
5. Sonra `main`'e birleştir.

## 5. Faz 5 sonrası (bir kez)

**iCloud şeması (TestFlight'tan önce):** Faz 5 yeni alanlar ve kayıt türleri ekledi. Sıra önemli:

1. Repo → **Actions** → **CloudKit şeması** → **Run workflow**. Şema geliştirme ortamına yüklenir.
2. https://icloud.developer.apple.com → **CloudKit Database** → `iCloud.com.hafifdombilimsi.ajan` → **Deploy Schema Changes** → canlıya al.
3. Ancak bundan sonra `main`'e birleştir; TestFlight derlemesi canlı şemayı kullanır.

**Cihazda:**

- **Bildirim izni:** Gün ekranındaki karttan "İzin ver". iPad'de bildirimler varsayılan kapalı (Ayarlar > Bildirimler ve gün ritmi).
- **Kontrol Merkezi / kilit ekranı:** Kontrol Merkezi'ni düzenle > Denetim ekle > "Ajan: hızlı görev" (uygulamayı açmadan sorar) ya da "Ajan: görev ekle" (uygulamayı açar). Kilit ekranında aynı kontroller alt köşelere, "Hızlı ekle" widget'ı da widget alanına eklenebilir.
- **Eylem düğmesi:** Ayarlar > Eylem Düğmesi > Kestirme > Ajan > "Görev ekle".
- **Odak modu:** Ayarlar > Odak > İş > Filtre ekle > Ajan > etiket seç (ör. İş). Odak açıkken widget'lar ve Ajan yalnızca bu etiketleri gösterir, diğer görevlerin hatırlatmaları susar.
- **Widget etiket filtresi:** Bugün, Sıradaki veya Hafta widget'ına uzun bas > Widget'ı düzenle > Etiket.
