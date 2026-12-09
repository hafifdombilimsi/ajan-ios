# Faz 6 Çalışma Planı: Klavye, Widget'lar, İş Takibi ve Güvenlik

> Durum: Uygulandı, 0.7.0 (Faz 7 ile birlikte). Ertelenen: hızlı girişte @kişi (hatırlatma sözdizimiyle çakışıyor) · Hazırlanma: 9 Aralık 2026
> Hedef sürüm: **0.6.0**, tek TestFlight derlemesi olarak toplu çıkacak.

## 1. Özet

Faz 5 (0.5.0) sorunsuz çalışıyor; iCloud eşitlemesi her açılışta güncelleniyor, kullanımda büyük bir sorun yok. Faz 6 iki parçadan oluşuyor: her gün hissedilen küçük rötuşlar (A-E) ajandayı iş takibinde daha güçlü yapan yeni özellikler (F-J) ve görevi zenginleştiren, veriyi koruyan eklemeler (K-P):

| # | Özellik | Kısa açıklama |
| --- | --- | --- |
| A | Klavyeyi kapatma | Boş yere dokununca ya da listeyi kaydırınca klavye kapanır |
| B | "Bitti" düğmesi | Klavyenin üstünde Apple'ın standart araç çubuğunda "Bitti" |
| C | Haftalık widget genişletme | Mevcut Hafta widget'ına küçük boy ve "bugünden itibaren 7 gün" seçeneği |
| D | Aylık widget genişletme | Mevcut Ay widget'ına orta boy, etiket filtresi ve görev yoğunluğu |
| E | iPad notu | iPad hiç denenmedi; risk listesi ve CI'da iPad simülatör ekran görüntüleri |
| F | Görev şablonları | Sık yapılan işler için hazır görev + adım listesi ("arıza ziyareti" gibi) |
| G | Mesai ve fazla çalışma takibi | Fazla mesai saatleri, çalışılan hafta sonları ve karşılığında hak edilen izin |
| H | Kurum raporu | Kurum bazında iş listesi ve sayıları; ay, yıl ya da özel aralık; PDF |
| I | Spotlight ve Siri | Görevler iPhone aramasında çıkar; Siri'ye yeni sorular ("yarın ne var", "kaç gün iznim kaldı") |
| J | Haftalık gözden geçirme | Pazar akşamı kısa ekran: geçen hafta, kalanlar, yeni haftaya taşıma |
| K | Face ID kilidi | Uygulama açılırken Face ID; Ayarlar'dan açılıp kapatılır (varsayılan kapalı) |
| L | Otomatik yedek | Haftada bir iCloud Drive'a yedek, son 8 yedek saklanır |
| M | Görevde kişi | Rehberden kişi bağlama; tek dokunuşla arama, mesaj, WhatsApp |
| N | Görevde adres | Adres ekleme; tek dokunuşla Haritalar'da yol tarifi (konum takibi yok) |
| O | Göreve dosya ekleme | Fotoğraf, PDF, tutanak doğrudan göreve |
| P | Yıllık izin planı | 12 ay tek ekranda: tatiller, izinler, köprü fırsatları |

**Kapsam dışı:** Canlı Etkinlik / Dynamic Island (Selim istemiyor: pil tüketiyor, gereksiz). Apple Watch, konum tabanlı hatırlatma.

A-E şemaya dokunmaz. F, G ve O yeni kayıt türü, M ve N görev kaydına yeni alan ekler (yalnızca ekleme, bkz. 3.3); bu yüzden Faz 5'teki gibi CloudKit şeması derlemeden **önce** canlıya alınır.

## 2. Mevcut durumdan çıkan tespitler

- **Metin alanları** (`TextField`): Gün ekranı hızlı giriş ve not (`DayScreen.swift`), görev ayrıntısı ve alt adımlar (`TaskDetail.swift`), seri düzenleyici, etiket/kurum/alışkanlık düzenleyicileri (`Faz5Settings.swift`, `SettingsScreen.swift`), izin notu (`LeaveScreen.swift`), tarama satırları (`DayExtras.swift`) ve arama (`SearchScreen.swift`, `.searchable`). Hiçbirinde klavyeyi kapatan bir mekanizma yok; yalnızca hızlı girişte `@FocusState` var.
- **Çok satırlı alanlar** (`axis: .vertical`): Görev başlığı, not ve hızlı giriş çok satırlı. Bu alanlarda Return yeni satır açabildiği için klavyeyi kapatmanın tek doğal yolu "Bitti" düğmesi oluyor. Kullanıcının fark ettiği eksik tam olarak bu.
- **Widget'lar** (`Widgets/AjanWidgets.swift`): Haftalık ve aylık widget **zaten var**, ama dar:
  - `WeekWidget` ("Hafta"): orta ve büyük, etiket filtresi var. Hafta pazartesiden başlıyor; küçük boyu yok.
  - `MonthWidget` ("Ay"): **yalnızca büyük**, `StaticConfiguration` olduğu için etiket filtresi yok. Gün başına tek bir nokta var, yoğunluk farkı görünmüyor.
  - Bugün widget'ı (`TodayWidget`) orta ve büyük; küçük boyda onun yerine "Sıradaki" var.
  - Selim galeride Hafta ve Ay widget'larını ilk bakışta gözden kaçırdı; yani ad ve açıklamalar yeterince göze çarpmıyor. Netleşecek (bkz. 5.3, 5.4).
- **Özet ekranı** (`SummaryScreen.swift`): Hafta/Ay/Yıl seçimi ve "Kurumlara göre" çubuk grafiği zaten var. Kurum raporu (H) bunun üstüne kurulur: grafikten kuruma dokununca iş listesi, özel aralık ve PDF eklenir.
- **PDF** (`Export.swift`, `WeekPDF`): Haftalık PDF düzeni hazır; kurum raporu aynı yöntemle (SwiftUI görünümü > PDF) üretilir.
- **Siri** (`Shared/Intents.swift`, `AjanShortcuts`): "Görev ekle", "Bugün ne var?", "Kalanları taşı" zaten var. Spotlight dizini hiç yok (`CoreSpotlight` kullanılmıyor).
- **Hafta sonu çalışma** (`WorkedWeekend`): Hangi hafta sonunun çalışıldığı biliniyor ama saat, fazla mesai ve karşılığındaki izin tutulmuyor. İzin türleri: yıllık, mazeret, rapor, ücretsiz (`LeaveType`).
- **Akşam kapanışı** (`EveningReviewSheet`) ve `CarryOverPlanner`: Haftalık gözden geçirme (J) bunları haftalık ölçekte yeniden kullanır.
- **iPad**: `project.yml` içinde `TARGETED_DEVICE_FAMILY: "1,2"`, yani uygulama iPad'e de kuruluyor ama Selim'in iPad'i olmadığı için hiç denenmedi. CI (`ios.yml`) yalnızca derliyor, simülatörde çalıştırmıyor.

## 3. Mimari kararlar

### 3.1 Klavye davranışı tek yerden

Her ekrana ayrı ayrı kod eklemek yerine `App/Views/KeyboardDismiss.swift` içinde tek bir değiştirici (modifier) yazılır:

```swift
extension View {
    /// Liste kaydırınca, boş yere dokununca klavyeyi kapatır; klavyenin üstüne "Bitti" koyar.
    func ajanKeyboard() -> some View { modifier(AjanKeyboardModifier()) }
}
```

İçeriği:

1. `.scrollDismissesKeyboard(.interactively)`: `List`/`Form`/`ScrollView` kaydırılınca klavye aşağı iner (iOS Notlar ve Mesajlar'daki davranış).
2. `.toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Bitti") { dismissKeyboard() } } }`: Apple'ın yerel klavye araç çubuğu. Metin `.bold()`, sağa yaslı.
3. Boş alana dokunma: Arka plana `.contentShape(Rectangle())` + `.simultaneousGesture(TapGesture().onEnded { dismissKeyboard() })`. `simultaneousGesture` seçildi çünkü düz `.onTapGesture` liste satırlarındaki düğmeleri ve onay kutularını yutabiliyor.
4. `dismissKeyboard()`: `UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)`. `@FocusState` kullanan yerlerde (hızlı giriş) ayrıca `entryFocused = false`.

Değiştirici her `NavigationStack`'in kök görünümüne bir kez uygulanır (Gün, Hafta, Ay, Özet, İzin, Ayarlar ve tüm sayfa (sheet) düzenleyicileri). Aynı ağaçta iki kez uygulanırsa "Bitti" iki kez çıkar; bu yüzden alt görünümlerde **kullanılmaz** (bkz. 10. Riskler).

### 3.2 Widget'lar mevcut sağlayıcıları kullanır

Yeni veri okuma kodu yazılmaz. `FilteredDaysProvider(range:)` zaten `.today`, `.week`, `.month` aralıklarını biliyor. Değişiklikler:

- `MonthWidget`, `StaticConfiguration`'dan `AppIntentConfiguration` + `WidgetFilterIntent`'e geçer, böylece etiket filtresi Hafta ve Bugün ile aynı olur.
- `WidgetFilterIntent`'e opsiyonel bir parametre eklenir: **Hafta başlangıcı** (`Pazartesi` / `Bugün`). Varsayılan Pazartesi, yani mevcut kurulu widget'lar değişmez.
- Widget `kind` adları **değişmez** (`WeekWidget`, `MonthWidget`). Değişirse ana ekrandaki widget'lar kaybolur.

### 3.3 Yalnızca ekleme yapan şema değişiklikleri

Faz 5'teki kural sürer: canlı iCloud şemasında alan silinmez, yeniden adlandırılmaz. Yeni kayıt türleri ayrı, metin kimlikle bağlanır (`parentUID` deseni).

### 3.4 Cihaza özel ayarlar

Face ID kilidi (K), otomatik yedek (L) ve Spotlight (I) anahtarları **cihaza özel**dir, iCloud'a eşitlenmez (Faz 5'teki "Bildirimler bu cihazda" gibi `UserDefaults`'ta durur). Telefonda kilit açıkken iPad'de kapalı olabilir.

### 3.5 Spotlight dizini cihazda kalır

`CoreSpotlight` dizini yalnızca bu cihazın aramasında kullanılır, Apple'a ya da başka bir yere gönderilmez. Görev eklenince/değişince/silinince dizin güncellenir; iCloud'dan gelen değişiklikte de aynı yol çalışır. Ayarlarda "Görevler iPhone aramasında görünsün" anahtarı olur (varsayılan açık); kapatılınca dizin tamamen silinir.

## 4. Veri modeli

Mevcut modeller değişmez. Yeni kayıt türleri (`schema.ckdb`'ye eklenecek):

| Model | Alanlar | Not |
| --- | --- | --- |
| `TaskTemplate` | `uid`, `name`, `title`, `detail`, `stepsText` (satır satır adımlar), `tagUIDs`, `orgShortName?`, `priority`, `minuteOfDay?`, `order`, `useCount` | Şablon (F) |
| `OvertimeEntry` | `uid`, `dayISO`, `minutes`, `kindRaw` (`weekday` / `weekend` / `holiday`), `note`, `createdAt` | Fazla mesai kaydı (G) |
| `TaskAttachment` | `uid`, `parentUID`, `fileName`, `typeRaw` (`image` / `pdf` / `other`), `data` (`.externalStorage`), `thumbnail?`, `ocrText`, `createdAt` | Göreve ek dosya (O) |

`AgendaItem`'a eklenen opsiyonel alanlar (eski kayıtlarda boş):

| Alan | Not |
| --- | --- |
| `contactName`, `contactPhone`, `contactEmail` | Kişi (M). Rehber kimliği cihazdan cihaza değiştiği için ad ve numara metin olarak saklanır |
| `address`, `latitude?`, `longitude?` | Adres (N). Koordinat yalnızca adres arandığında bir kez yazılır |

- İzin türlerine **telafi izni** eklenir (`LeaveType.compensatory`, ham değer `"compensatory"`). Eski sürüm bu değeri tanımazsa yıllık izin sanar; bu yüzden iki cihaz aynı sürüme geçene kadar telafi izni girilmemesi test notuna yazılır.
- Yedek biçimi **v3** olur: şablonlar, mesai kayıtları, görev kişi/adres alanları ve ekler eklenir (ekler isteğe bağlı, bkz. 5.12); v1 ve v2 yedekleri okunmaya devam eder.
- Haftalık gözden geçirme (J) yeni kayıt istemez; gözden geçirme notu o pazarın `DayNote`'una eklenir.

## 5. Özellik ayrıntıları

### 5.1 Klavyeyi kapatma (A)

- Boş yere dokununca klavye kapanır: Gün ekranının görev listesi alanı, ayrıntı ve düzenleyici formlarındaki boşluklar.
- Liste kaydırılınca klavye parmakla birlikte iner (`.interactively`).
- Hızlı giriş çubuğunda metin yazılmışken klavye kapanırsa metin **silinmez**, kullanıcı geri dönüp devam edebilir.
- Arama ekranında (`.searchable`) iOS'un kendi "Vazgeç" düğmesi var; orada yalnızca kaydırınca kapanma eklenir.

### 5.2 "Bitti" düğmesi (B)

- Klavyenin üstünde, sağda kalın "Bitti". Apple'ın Notlar, Hatırlatıcılar gibi uygulamalardaki standart araç çubuğu.
- Hızlı girişte "Bitti" yalnızca klavyeyi kapatır, görevi **eklemez** (eklemek için Return ya da yukarı ok düğmesi). Yanlışlıkla yarım görev eklenmesin diye.
- Tek satırlı alanlarda (kurum kısaltması, etiket adı, alt adım) da görünür; tutarlılık için her yerde aynı.
- Şu an sayı klavyeli (`.numberPad`) alan yok; ileride eklenirse Return tuşu olmadığından "Bitti" orada zorunlu olur.

### 5.3 Haftalık widget (C)

Mevcut `WeekWidget` korunur, genişletilir:

| Boy | Şu an | Faz 6 |
| --- | --- | --- |
| Küçük (`systemSmall`) | Yok | **Yeni:** 7 günlük şerit; her gün için harf, tarih ve açık iş sayısı. Dokununca o gün açılır (küçük widget tek bağlantı destekler, bu yüzden bugüne gider). |
| Orta (`systemMedium`) | 7 sütun, açık/toplam sayısı | Aynı; tatil ve izin renkleri korunur. Bugünün sütunu vurgulu çerçeve alır. |
| Büyük (`systemLarge`) | 7 sütun, günde 6 görev | Aynı; saatli görevlerde saat önde gösterilir. |

- Yeni ayar: **Hafta başlangıcı** Pazartesi (ajandadaki gibi) ya da Bugün (önümüzdeki 7 gün). Cuma günü "gelecek hafta"yı görmek isteyenler için.
- Ad ve açıklama daha açık olur: "Haftalık ajanda" / "Haftanın 7 günü; tatiller ve açık işler."

### 5.4 Aylık widget (D)

Mevcut `MonthWidget` korunur, genişletilir:

| Boy | Şu an | Faz 6 |
| --- | --- | --- |
| Küçük | Yok | **Değerlendirildi, eklenmeyecek.** 42 gün küçük karede okunmuyor; tarih sayıları 9 pt'nin altına düşüyor. |
| Orta (`systemMedium`) | Yok | **Yeni:** Bu hafta ve gelecek 2 hafta (3 satır x 7 gün), günler büyük; ay geçişi satır içinde gösterilir. Tam ay görünümünün okunabilir kısaltması. |
| Büyük (`systemLarge`) | Tam ay, gün başına tek nokta | Tam ay; nokta yerine **yoğunluk**: 1-2 iş tek nokta, 3-4 iki nokta, 5+ üç nokta. İzinli günler yeşil zemin (izin bilgisi `DaySnapshot`'a eklenir). |
| Ekstra büyük (`systemExtraLarge`) | Yok | **Yalnızca iPad.** Tam ay, her günün altında ilk 2 görevin başlığı. iPad denenemediği için en sona bırakılır, istenirse çıkarılır (bkz. 5.5). |

- Etiket filtresi eklenir (3.2): "Ay (İş)" gibi ayrı widget'lar kurulabilir.
- Ad ve açıklama: "Aylık takvim" / "Ayın tamamı; tatiller, izinler ve iş yoğunluğu."

### 5.5 iPad (E)

Selim'in iPad'i olmadığı için **iPad'de hiçbir sürüm denenmedi**. Uygulama iPad'e kurulabiliyor ve iCloud eşitlemesi kâğıt üzerinde çalışmalı, ama ekran düzeni, klavye ve widget'lar doğrulanmadı. Faz 6'da:

- **CI'da iPad ekran görüntüleri:** `ios.yml`'e ayrı bir iş eklenir: iPad simülatöründe (ör. iPad Air 11") uygulama örnek veriyle açılır, Gün, Hafta, Ay, Özet, İzin ve Ayarlar ekranlarının görüntüleri yatay ve dikey alınıp derleme çıktısı (artifact) olarak yüklenir. Selim bunlara tarayıcıdan bakarak düzenin bozuk olup olmadığını görebilir. Bu TestFlight'a etki etmez, yalnızca kontrol amaçlı.
- **Bilinen riskli noktalar** (iPad'e özgü, denenemeden düzeltilmeyecek, yalnızca not):
  - Geniş ekranda listeler çok yayvan kalabilir; gerekirse içerik genişliği sınırlanır (`.frame(maxWidth: 700)`).
  - Harici klavye takılıyken klavye araç çubuğu ("Bitti") görünmez; bu iOS'un normal davranışı, sorun değil.
  - Sayfa (sheet) düzenleyiciler iPad'de form sayfası olarak ortada açılır; boyut kontrol edilmeli.
  - Bildirimler iPad'de varsayılan kapalı (Faz 5 kararı), değişmiyor.
- **Karar:** CI görüntülerinde ciddi bir bozukluk çıkarsa ya iPad düzeni düzeltilir ya da geçici olarak `TARGETED_DEVICE_FAMILY: "1"` yapılıp iPad desteği kapatılır (bkz. 11).

### 5.6 Görev şablonları (F)

Sık tekrar eden ama tarihi belli olmayan işler için (tekrarlayan görevden farkı bu: şablon elle, istenen gün kullanılır).

- **Oluşturma:** Görev ayrıntısında "Şablon olarak kaydet" (başlık, not, adımlar, etiket, kurum, öncelik ve varsa saat alınır) ya da Ayarlar > Şablonlar'dan sıfırdan.
- **Kullanma:**
  - Hızlı giriş çubuğunda `/` yazınca şablon listesi açılır: `/arıza EGM yarın` "Arıza ziyareti" şablonunu EGM kurumuyla yarına ekler. `QuickEntryParser` şablon adını ve kalan metni ayırır (AjandaCore'da, test edilir).
  - Gün ekranında "+" menüsünde "Şablondan ekle".
  - Siri/Kısayollar: "Ajan'a arıza ziyareti şablonunu ekle".
- **Adımlar** görevin alt görevleri (`SubTask`) olarak açılır; şablon sonradan değişse de önceden açılmış görevler etkilenmez.
- Şablon listesi en çok kullanılandan başlar (`useCount`).
- Örnek şablonlar (ilk açılışta önerilir, silinebilir): "Arıza ziyareti", "Toplantı hazırlığı", "Rapor teslimi".

### 5.7 Mesai ve fazla çalışma takibi (G)

- **Kayıt:** Gün ekranında "Mesai" satırı: "+2 saat fazla mesai". Hafta sonu ya da tatilde "Bu gün çalıştım" işaretlenince (mevcut `WorkedWeekend`) saat sorulur, varsayılan 8 saat.
- **Özet:** İzin ekranına "Mesai" kartı eklenir:
  - Bu ay / bu yıl toplam fazla mesai saati
  - Çalışılan hafta sonu ve tatil günü sayısı
  - Hak edilen telafi izni, kullanılan telafi izni, kalan
- **Hesap kuralı ayarlanabilir** (kurumdan kuruma değişiyor): "1 gün izin = 8 saat" ve "hafta sonu/tatil çalışması 1 günü = kaç gün izin" (varsayılan 1). Hesap `OvertimeLedger` adıyla AjandaCore'da, test edilir.
- **Telafi izni** izin ekranından normal izin gibi girilir, mesai bakiyesinden düşer; yıllık izin bakiyesine dokunmaz.
- PDF: aylık mesai dökümü (gün, saat, not), amire vermek için.

### 5.8 Kurum raporu (H)

Özet ekranındaki "Kurumlara göre" grafiği genişler:

- Grafikte kuruma dokununca o kurumun bu aralıktaki işleri listelenir (tarih, başlık, durum, varsa alt adım ilerlemesi).
- Aralık seçimine **Özel** eklenir (iki tarih arası), Hafta/Ay/Yıl korunur.
- Her kurum için: toplam iş, biten, açık, ertelenen, en yoğun ay.
- **PDF:** "Kurum raporu" tek kurum ya da tüm kurumlar için; başlıkta aralık, altında iş listesi. `WeekPDF` ile aynı yöntem.
- Etiket filtresi de uygulanabilir ("EGM, yalnızca İş").

### 5.9 Spotlight ve Siri (I)

- **Spotlight:** Görevler (başlık, not, alt adımlar, kurum, tarih) iPhone aramasında çıkar; dokununca uygulama o görevi açar. Son 1 yıl ve gelecekteki görevler dizinlenir, daha eskisi dizine girmez (uygulama içi aramayla bulunabilir). Ayrıntı ve kapatma anahtarı 3.5'te.
- **Yeni Siri komutları** (mevcut üç komutun yanına):
  - "Ajan yarın ne var?" / "Ajan bu hafta ne var?"
  - "Ajan kaç gün iznim kaldı?" (yıllık izin ve telafi izni bakiyesi)
  - "Ajan sıradaki iş ne?"
  - "Ajan'a şablondan ekle" (F)
- Görevler `AppEntity` olarak tanımlanır; böylece Kısayollar uygulamasında da "görev bul", "görevi tamamla" eylemleri çıkar.

### 5.10 Haftalık gözden geçirme (J)

- **Ne zaman:** Pazar 20:00 bildirim (ayarlanabilir, kapatılabilir). Pazar günü akşam kapanışının yerine geçer, iki bildirim gelmez. Bildirim planında tek bir yer kaplar (64 sınırına etkisi yok denecek kadar az).
- **Ekran** (`WeeklyReviewSheet`), üç bölüm:
  1. **Geçen hafta:** biten iş sayısı, tamamlama oranı, kurumlara göre dağılım, alışkanlık serileri.
  2. **Kalanlar:** açık işler listesi; her birine "Yeni haftaya taşı" (pazartesiye ya da seçilen güne), "İptal", "Bırak". Tümünü taşıma düğmesi. Taşıma mevcut erteleme yolunu kullanır (eski günde iz kalır).
  3. **Gelecek hafta:** tatiller, izinler, saatli görevler, takvim etkinlikleri; çok yoğun gün varsa uyarı ("Çarşamba 7 iş").
- İsteğe bağlı kısa not alanı ("Bu hafta neler öğrendim") o pazarın gün notuna eklenir.
- Uygulama içinden de açılır: Özet ekranında "Haftayı gözden geçir".

### 5.11 Face ID kilidi (K)

- **Ayarlar > Güvenlik > "Face ID ile kilitle"** anahtarı. Varsayılan **kapalı**; açılınca bir kez Face ID sorulur (yanlışlıkla kilitlenmesin diye).
- **Ne zaman sorar:** Uygulama açılırken ve arka plandan dönünce. Süre seçilebilir: hemen, 1 dk, 5 dk (varsayılan), 15 dk. Kısa geçişlerde (kamera açıp tarama yapmak gibi) sorup durmasın diye.
- Face ID tanımazsa iPhone şifresine düşer (`LocalAuthentication`, `.deviceOwnerAuthentication`); uygulamaya özel ayrı şifre yok, unutulacak bir şey eklenmez.
- Kilitliyken uygulama içeriği bulanık bir kapakla gizlenir; uygulama değiştiricide de (`scenePhase` `.inactive`) görünmez.
- **Kapsamı dışında kalanlar** (Ayarlar'da açıklama satırı olarak yazılır): widget'lar, bildirimler ve Siri cevapları kilitten etkilenmez, çünkü iOS bunları uygulama açılmadan gösterir. İsteyen için ek anahtar: "Bildirimlerde görev adını gizle" ("1 görevin var" gibi genel metin).
- `Info.plist`'e `NSFaceIDUsageDescription`: "Ajan'ı yalnızca senin açabilmen için."

### 5.12 Otomatik yedek (L)

- **Ayarlar > Yedek > "Otomatik yedek"** anahtarı, varsayılan **açık**. Haftada bir (pazar), uygulama açılışında ya da arka plan görevinde (`BGProcessingTask`) son yedek 7 günden eskiyse alınır.
- **Nereye:** iCloud Drive'da "Ajan" klasörü (`NSUbiquitousContainers` ile Dosyalar uygulamasında görünür). Mevcut `AjanBackup` (v3) JSON'u; dosya adı `Ajan-2026-12-13.json`.
- **Son 8 yedek** saklanır, eskisi silinir.
- Ekler (O) büyük olabileceği için ayrı anahtar: "Ekleri yedeğe kat" (varsayılan kapalı). Kapalıyken yedek yalnızca metin, küçük kalır.
- Ayarlarda "Son yedek: 13 Aralık, 21:04" satırı ve "Şimdi yedekle" düğmesi. Yedek 14 günden eskiyse (iCloud Drive kapalı vb.) ayarlarda turuncu uyarı.
- Geri yükleme mevcut akışla: Dosyalar'dan seç.
- Not: Veri zaten iCloud ile eşitleniyor; bu yedek, yanlışlıkla toplu silme ya da eşitleme sorununa karşı **zaman makinesi**.

### 5.13 Görevde kişi (M)

- Görev ayrıntısında "Kişi ekle": rehberden seçici (`CNContactPickerViewController`). Seçici sistem penceresi olduğu için **rehber izni istemez**.
- Seçilen kişinin adı ve seçilen numarası/e-postası göreve yazılır.
- Görev ayrıntısında ve gün listesinde satırda küçük düğmeler: **Ara**, **Mesaj**, **WhatsApp** (`whatsapp://send?phone=`; WhatsApp yüklü değilse gizlenir), **E-posta**.
- Hızlı girişte `@` ile kişi: `@Ahmet yarın ara` rehberde Ahmet'i arar, birden çok eşleşme varsa sorar (bu yol rehber izni ister; izin verilmezse `@` yalnızca metin olarak kalır).
- Şablona (F) kişi de kaydedilebilir ("Bakım ziyareti" hep aynı sorumluya).

### 5.14 Görevde adres (N)

- Görev ayrıntısında "Adres ekle": yazarken öneri (`MKLocalSearchCompleter`), ya da Haritalar'dan paylaşılan konum.
- Tek dokunuşla **Yol tarifi** (Apple Haritalar; Google Haritalar/Yandex yüklüyse seçenek olarak).
- **Konum izni istenmez**, konum takibi yoktur, pil tüketmez. Uygulama yalnızca adresi saklar; yol tarifini Haritalar uygulaması yapar.
- Aynı gün adresli birden çok görev varsa gün ekranında "Rotayı aç" (sıradaki adresler Haritalar'da).
- Kuruma varsayılan adres tanımlanabilir (`OrgEntry`'ye opsiyonel `address` alanı, yalnızca ekleme). Kurumlu görevde adres boşsa kurumun adresi önerilir.

### 5.15 Göreve dosya ekleme (O)

- Görev ayrıntısında "Ek": **Fotoğraf çek**, **Fotoğraflardan seç**, **Belge tara** (mevcut tarama altyapısı, `Scanning.swift`), **Dosyalardan seç** (PDF vb.).
- Ekler görev ayrıntısında küçük resimlerle listelenir, dokununca Quick Look ile açılır, paylaşılabilir.
- Taranan belgelerin ve fotoğrafların metni (OCR) mevcut yöntemle çıkarılır ve **aramaya** (uygulama içi ve Spotlight) dahil edilir.
- Boyut: fotoğraflar 2048 px'e küçültülür ve HEIC/JPEG sıkıştırılır; tek ek en fazla 20 MB. iCloud kotası için Ayarlar'da "Eklerin kapladığı alan: 84 MB" satırı.
- Görev silinince ekleri de silinir (`parentUID` ile).
- Mevcut gün taraması (`PageScan`) olduğu gibi kalır; istenirse gün taraması bir göreve taşınabilir ("Bu sayfayı göreve ekle").

### 5.16 Yıllık izin planı (P)

- İzin ekranında "Yıl planı" düğmesi; yeni ekran `YearPlanScreen`.
- 12 küçük ay tek ekranda (iPhone'da 3x4, kaydırmalı). Renkler mevcut düzende: tatil kırmızı, yarım gün pembe, hafta sonu turkuaz, izinli günler yeşil, çalışılan hafta sonu turuncu.
- **Köprü fırsatları** (`BridgeAdvisor`, Faz 5) yıl üzerinde sarı çerçeveyle gösterilir; dokununca "2 gün izinle 5 gün tatil" ve "İzin olarak ekle".
- **Taslak izin:** Planlanan ama henüz kesinleşmemiş izinler kesik çizgiyle; bakiye hesabında ayrı satır ("Planlanan: 6 gün, kalan olur: 9 gün"). Taslak, `LeaveEntry`'ye opsiyonel `isDraft` alanı olarak eklenir (yalnızca ekleme).
- Üstte özet: yıllık hak, kullanılan, planlanan, kalan; yenileme tarihi (5 Mart kuralı).
- Yıl değiştirilebilir (gelecek yılı planlamak için); resmi tatil verisi o yıl için yoksa uyarı.
- PDF: yıl planı tek sayfa, amire izin planı vermek için.

## 6. Ekran ve ayar değişiklikleri

- Tüm ekranlar ve düzenleyiciler: `.ajanKeyboard()` (görünür tek fark klavyenin üstündeki "Bitti").
- Widget seçenekleri widget'ın kendi düzenleme ekranında (uzun bas > Widget'ı Düzenle).
- Ayarlar'a yeni bölümler: **Şablonlar** (liste, düzenle, sırala), **Mesai** (izin karşılığı kuralları), **Haftalık gözden geçirme** (gün, saat, aç/kapat), **Spotlight** (aç/kapat), **Güvenlik** (Face ID kilidi aç/kapat, kilit süresi, bildirimlerde görev adını gizle), **Yedek** (otomatik yedek aç/kapat, ekleri yedeğe kat, son yedek, şimdi yedekle).
- Gün ekranı: "+" menüsünde "Şablondan ekle"; gün notunun yanında "Mesai" satırı.
- Görev ayrıntısı: Kişi, Adres ve Ekler bölümleri; satırda Ara/Mesaj/WhatsApp ve Yol tarifi düğmeleri.
- İzin ekranı: "Mesai" kartı, telafi izni türü ve "Yıl planı".
- Özet ekranı: kurum satırına dokunma, Özel aralık, "Kurum raporu (PDF)", "Haftayı gözden geçir".

## 7. Widget özeti (Faz 6 sonrası)

| Widget | Küçük | Orta | Büyük | Ekstra büyük (iPad) | Kilit ekranı |
| --- | --- | --- | --- | --- | --- |
| Bugün | (Sıradaki) | ✓ | ✓ | | |
| Sıradaki | ✓ | | | | |
| Haftalık ajanda | **yeni** | ✓ | ✓ | | |
| Aylık takvim | | **yeni** | ✓ (yoğunluk) | **yeni** | |
| Yaklaşanlar | ✓ | ✓ | | | |
| İzin | ✓ | | | | |
| Kilit ekranı / hızlı ekle | | | | | ✓ |

## 8. Uygulama sırası

1. `KeyboardDismiss.swift` değiştiricisi ve Gün ekranı (en çok kullanılan yer).
2. Diğer ekranlar ve tüm düzenleyici sayfaları.
3. `MonthWidget`'ın `AppIntentConfiguration`'a geçişi ve filtre.
4. `WidgetFilterIntent`'e hafta başlangıcı parametresi.
5. Haftalık küçük boy.
6. Aylık orta boy ve büyük boyda yoğunluk noktaları.
7. CI'a iPad simülatör ekran görüntüsü işi.
8. Görüntülere göre gerekirse iPad düzeltmeleri ve ekstra büyük aylık widget.
9. AjandaCore: `QuickEntryParser` şablon sözdizimi, `OvertimeLedger`, kurum raporu toplama; testleriyle.
10. `TaskTemplate`, `OvertimeEntry`, `TaskAttachment` modelleri, `AgendaItem` kişi/adres alanları, `OrgEntry.address`, `LeaveEntry.isDraft`, `LeaveType.compensatory`; **CloudKit şemasını canlıya al** (Faz 5'teki iş akışı).
11. Şablonlar (F): ayarlar, "Şablon olarak kaydet", `/` girişi, Siri.
12. Mesai (G): gün ekranı satırı, izin kartı, telafi izni, aylık PDF.
13. Kurum raporu (H): özet ekranı genişletme ve PDF.
14. Haftalık gözden geçirme (J): ekran, bildirim, akşam kapanışıyla birleşme.
15. Spotlight ve yeni Siri komutları (I).
16. Face ID kilidi (K): ayar anahtarı, kapak, kilit süresi.
17. Görevde kişi ve adres (M, N).
18. Göreve dosya ekleme (O), OCR'ın aramaya katılması.
19. Yıllık izin planı (P).
20. Yedek v3 ve otomatik yedek (L), iCloud Drive klasörü.
21. Sürüm 0.6.0, tek TestFlight derlemesi.

## 9. Test planı

Saf mantık AjandaCore'da Linux CI'da (`core-tests.yml`) test edilir: şablon sözdizimi (`/arıza EGM yarın`), `OvertimeLedger` (saat, gün, telafi bakiyesi), kurum raporu toplama, yedek v2 > v3 dönüşümü. Klavye ve widget'lar arayüz işi, cihazda denenir. Cihazda kontrol listesi:

- [ ] Gün ekranında hızlı girişe yazarken listede boş yere dokununca klavye kapanıyor, yazılan metin duruyor.
- [ ] Listeyi kaydırınca klavye aşağı iniyor.
- [ ] Boş yere dokunma görev onay kutusunu ve satır dokunuşunu bozmuyor.
- [ ] "Bitti" görev ayrıntısı, not, alt adım, seri, etiket, kurum, alışkanlık ve izin ekranlarında görünüyor ve tek kez görünüyor.
- [ ] Hızlı girişte "Bitti" görev eklemiyor, yalnızca klavyeyi kapatıyor.
- [ ] Önceden kurulu Hafta ve Ay widget'ları güncellemeden sonra ana ekrandan kaybolmuyor.
- [ ] Haftalık küçük widget doğru 7 günü ve tatil renklerini gösteriyor.
- [ ] "Bugün" başlangıçlı haftalık widget ay ve yıl geçişinde doğru.
- [ ] Aylık orta widget ay geçişini (ör. 29 Aralık - 18 Ocak) doğru gösteriyor.
- [ ] Aylık widget etiket filtresiyle yalnızca o etiketin yoğunluğunu gösteriyor.
- [ ] CI iPad ekran görüntüleri derleme çıktısında var ve açılıyor.
- [ ] Şablondan eklenen görev adımlarıyla açılıyor; `/arıza EGM yarın` doğru gün ve kurumla ekleniyor.
- [ ] Şablon düzenlenince önceden açılmış görevler değişmiyor.
- [ ] Hafta sonu "çalıştım" işaretlenince saat soruluyor; mesai kartı toplamları doğru.
- [ ] Telafi izni girilince mesai bakiyesi düşüyor, yıllık izin bakiyesi değişmiyor.
- [ ] Kurum raporu PDF'i seçilen aralık ve kurumla doğru iş listesini veriyor.
- [ ] Görev iPhone aramasında çıkıyor, dokununca açılıyor; görev silinince aramadan da kalkıyor; anahtar kapatılınca dizin boşalıyor.
- [ ] "Ajan yarın ne var?" ve "kaç gün iznim kaldı?" doğru cevap veriyor.
- [ ] Pazar akşamı tek bildirim geliyor (akşam kapanışı ayrıca gelmiyor); gözden geçirmede taşıma eski günde iz bırakıyor.
- [ ] Face ID varsayılan kapalı; Ayarlar'dan açınca uygulama açılışta ve seçilen süreden sonra Face ID istiyor; kapatınca istemiyor.
- [ ] Face ID başarısızsa iPhone şifresiyle açılıyor; uygulama değiştiricide içerik görünmüyor.
- [ ] Otomatik yedek iCloud Drive > Ajan klasöründe görünüyor, 8'den fazla birikmiyor; "Şimdi yedekle" çalışıyor.
- [ ] Rehberden kişi seçmek izin istemiyor; Ara/Mesaj/WhatsApp doğru numarayı açıyor.
- [ ] Adresli görevde "Yol tarifi" Haritalar'ı açıyor; uygulama hiçbir zaman konum izni istemiyor.
- [ ] Göreve fotoğraf, taranan belge ve PDF eklenebiliyor; taranan metin aramada bulunuyor; görev silinince ekler siliniyor.
- [ ] Ek iPad/diğer cihaza iCloud ile geliyor.
- [ ] Yıl planında tatiller, izinler ve köprüler doğru; taslak izin bakiyede ayrı görünüyor.
- [ ] v2 yedek yeni sürüme yükleniyor; v3 yedek şablon, mesai, kişi, adres ve (seçiliyse) ekleri taşıyor.
- [ ] Faz 5 verisi ve iCloud eşitlemesi güncelleme sonrası kayıpsız.

## 10. Riskler ve önlemler

| Risk | Önlem |
| --- | --- |
| Boş yere dokunma hareketi satırdaki düğmeleri yutar | `simultaneousGesture` kullanılır; test listesinde ayrı madde var |
| Klavye araç çubuğu iç içe görünümlerde iki kez çıkar | Değiştirici yalnızca `NavigationStack` köklerine uygulanır |
| SwiftUI'nin `.keyboard` araç çubuğu sayfalarda (sheet) bazen görünmüyor (bilinen iOS hatası) | Sayfanın kendi `NavigationStack`'ine ayrıca uygulanır; olmazsa `safeAreaInset` ile kendi çubuğumuz |
| `MonthWidget` yapılandırma türü değişince kurulu widget sıfırlanır | `kind` aynı kalır; WidgetKit bu geçişte widget'ı genelde korur, filtre "Tümü" ile başlar. Testte kontrol edilir |
| iPad hiç denenmedi | CI ekran görüntüleri; gerekirse iPad desteği geçici kapatılır |
| Şema canlıya alınmadan derleme çıkarsa şablon ve mesai kayıtları eşitlenmez | 8. bölümdeki sıra (adım 10) |
| Eski sürüm telafi iznini tanımaz | Yalnızca ekleme; iki cihaz da 0.6.0'a geçmeden telafi izni girilmez (test notu) |
| Mesai/izin karşılığı kuralı kuruma göre değişir | Kural ayarlanabilir, varsayılanlar 11. bölümde |
| Spotlight'ta iş bilgileri görünür | Dizin yalnızca cihazda; ayarlardan kapatılabilir |
| Face ID açıkken widget/bildirimde görev adı görünür | Ayarlarda açıklama + "bildirimlerde görev adını gizle" anahtarı |
| Ekler iCloud kotasını doldurur | Sıkıştırma, 20 MB sınırı, kaplanan alan göstergesi; ekler yedeğe varsayılan katılmaz |
| iCloud Drive kapalıysa otomatik yedek sessizce başarısız olur | Ayarlarda son yedek tarihi ve 14 gün uyarısı |
| Rehber kimliği cihazlar arası değişir | Kişi metin olarak (ad + numara) saklanır |
| Tek toplu derleme | Her adım dalda CI'dan derlenir; istenirse ara dahili TestFlight derlemesi |

## 11. Karar bekleyen konular

Plan aşağıdaki varsayılanlarla ilerler; Selim farklı isterse kolayca değişir:

1. Hızlı girişte "Bitti" görevi **eklemez**, yalnızca klavyeyi kapatır.
2. Haftalık widget varsayılan başlangıcı **Pazartesi**.
3. Aylık widget **küçük boy eklenmez** (okunmuyor).
4. iPad ekstra büyük aylık widget **en sona**, CI görüntüleri iyi çıkarsa yapılır.
5. iPad ekran görüntülerinde ciddi bozukluk çıkarsa: düzeltilsin mi, yoksa iPad desteği bir sonraki faza kadar kapatılsın mı?
6. ✅ Mesai kuralı (Selim): **Pazar ve resmi tatilde çalışılan 1 gün = 1 gün** telafi izni. **Cumartesi** kurumda mesai günü sayıldığı için çalışılsa da **izin kazandırmaz**. Hafta içi fazla mesai saatleri yalnızca kaydedilir (ayardan istenirse 8 saat = 1 gün izne çevrilir, varsayılan kapalı).
7. ✅ Telafi izninin son kullanma süresi **yok**, birikir.
8. Haftalık gözden geçirme **Pazar 20:00**, varsayılan açık.
9. Spotlight varsayılan **açık**.
10. Örnek şablonlar: **Arıza ziyareti, Toplantı hazırlığı, Rapor teslimi**.
11. Face ID kilidi varsayılan **kapalı**, açıkken kilit süresi **5 dk**.
12. Otomatik yedek varsayılan **açık**, haftada bir, **son 8** yedek; ekler varsayılan yedeğe **katılmaz**.
13. Tek ek en fazla **20 MB**.

## 12. Sonraki fazlara bırakılanlar

- Faz 5'ten devredenler: konum tabanlı hatırlatma, Apple Watch, el yazısını göreve çevirme, paylaşılan listeler.
- Canlı Etkinlik / Dynamic Island: istenmedi (pil). Yeniden gündeme gelmeyecek.
- iPad'e özel iki sütunlu düzen (kenar çubuğu + gün), gerçek bir iPad'de denenebildiğinde.
