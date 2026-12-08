# Faz 5 Çalışma Planı: Hatırlatıcılar, Tekrar, Etiketler ve Akıllı Ajanda

> Durum: Uygulandı (dal: claude/project-thread-s9h3wd), TestFlight bekliyor · Hazırlanma: 8 Aralık 2026
> Hedef sürüm: **0.5.0**, tek TestFlight derlemesi olarak çıkacak.

## 1. Özet

Faz 0-4 ve iCloud eşitlemesiyle Ajan, kağıt ajandayı tamamlayan sağlam bir günlük araç oldu. Faz 5'in amacı Ajan'ı **kendiliğinden hatırlatan ve düzen tutan** bir ajandaya çevirmek:

| # | Özellik | Kısa açıklama |
| --- | --- | --- |
| A | Hatırlatıcılar | Saatli göreve bildirim; 5 dk, 15 dk, 1 saat, 1 gün önce ve özel süre; görev başına birden çok hatırlatma |
| B | Bildirimden erteleme ve tamamlama | "10 dk sonra", "1 saat sonra", "Yarın sabah", "Tamamla" düğmeleri |
| C | Sabah özeti | Günün işleri, takvim etkinlikleri, dünden kalanlar |
| D | Akşam kapanışı | "Bugün 2 iş açık kaldı, yarın 4 iş var" ve tek dokunuşla yarına taşıma |
| E | Kaçırılan işler | Yapılmayan görevlerin ertesi güne taşınması (sor / otomatik / kapalı) |
| F | Tekrarlayan görevler | Her gün, her pazartesi, her ayın 1'i, ayın son iş günü... |
| G | iPhone Takvim entegrasyonu | Etkinlikler gün, hafta, ay ekranlarında, widget'ta ve sabah özetinde |
| H | Kilit ekranı ve Kontrol Merkezi hızlı ekleme | Uygulamayı açmadan görev ekleme, doğal dil ile tarih/saat |
| I | Etiketler ve renkler | İş, kişisel gibi kategoriler; ekranlarda ve widget'ta filtre |
| J | Arama | Görev, not, alt görev ve taranmış sayfa metinlerinde arama |
| K | Alt görevler ve öncelik | Görevin içinde adımlar, önemli işler üstte |
| L | Odak modu bağı | İş odağında yalnızca iş etiketli görevler widget'ta ve bildirimde |
| M | İzin hatırlatmaları | Yenileme öncesi kalan izin uyarısı, resmi tatil öncesi köprü önerisi |

**Kapsam dışı:** Apple Watch, kağıt ajanda el yazısını göreve çevirme, konum tabanlı hatırlatma (sürekli konum takibi pil tüketir).

## 2. Mevcut durumdan çıkan tespitler

Plan, repodaki koda göre hazırlandı. Faz 5'i şekillendiren noktalar:

- **Veri modeli** (`Shared/Models.swift`): `AgendaItem` gün bilgisini `dayISO` metni, saati `minuteOfDay` olarak tutuyor. Kayıtlar arası bağlar ilişki (relationship) yerine metin kimlikle kuruluyor (`HabitCheck.habitUID` gibi). Faz 5 bu deseni sürdürür: CloudKit ile en sorunsuz yol bu.
- **iCloud şeması** (`ci/cloudkit/schema.ckdb`): Canlı ortamda alan silinemez, yeniden adlandırılamaz. Bu yüzden Faz 5'teki tüm değişiklikler **yalnızca ekleme**: yeni alanlar varsayılan değerli ya da opsiyonel, yeni kayıt türleri ayrı.
- **Kurumlar** (`OrgEntry`): Zaten renkli bir tür etiket. Etiketler bunun yerine geçmez, yanına gelir (kurum = karşı taraf, etiket = kategori). Ayrıntı 5.4'te.
- **Takvim**: `CalendarStore` ve `CalendarEventsSection` gün ekranında etkinlikleri salt okunur gösteriyor. Faz 5 bunu genişletir, sıfırdan başlamaz.
- **Kontrol Merkezi**: `QuickAddControl` var ama uygulamayı açarak çalışıyor. `AddTaskIntent` Siri'den zaten metin alabiliyor; hızlı ekleme bunun üstüne kurulur.
- **Ertele mantığı**: `ItemRow.move(to:)` eski günde "ertelendi" izi bırakıp yeni güne kopya açıyor. Kaçırılan işler ve bildirimden taşıma aynı yolu kullanır, böylece kağıt ajanda alışkanlığı korunur.
- **Widget yazması**: Widget, görevi uygulamayı açmadan tamamlayabiliyor (`ToggleItemIntent`). Faz 5'te bu, o görevin bekleyen bildirimlerini de iptal etmeli.
- **Yedek** (`AjanBackup`, `version = 1`): Yeni alanlar yedeğe eklenmezse geri yüklemede kaybolur. Sürüm 2'ye çıkar, eski yedekler okunmaya devam eder.
- **İzin kuralı** (`LeavePolicy`): Yenileme 5 Mart, kullanılmayan izin devrediyor. "Yıl sonu uyarısı" bu yüzden 31 Aralık'a değil **yenileme tarihine** bağlanır (ayrıntı 5.13).

## 3. Mimari kararlar

### 3.1 Bildirimler yerel olacak

Sunucu yok; tüm bildirimler cihazda `UNUserNotificationCenter` ile zamanlanır. Bunun getirdiği kurallar:

- **64 bekleyen bildirim sınırı.** `NotificationPlanner` her seferinde planı sıfırdan kurar: en yakın tarihten başlayarak en fazla 56 görev bildirimi, kalan yer sabah/akşam özetleri ve izin uyarıları için ayrılır. Uzak tarihli hatırlatmalar sıra gelince zamanlanır.
- **Sabit kimlikler.** `item-<uid>-<dakika>`, `morning-<gün>`, `evening-<gün>`, `snooze-<uid>`. Plan yeniden kurulduğunda aynı bildirim iki kez oluşmaz, silinen görevin bildirimi temizlenir.
- **Planın yeniden kurulduğu anlar:** görev eklenince/değişince, uygulama arka plana geçince, iCloud'dan değişiklik gelince (uygulamada `remote-notification` arka plan modu zaten açık), arka plan yenilemesinde (`BGAppRefreshTask`) ve widget'tan görev tamamlanınca.
- **İki cihaz sorunu.** Aynı veri iPhone ve iPad'de olduğu için iki cihaz da öter. Ayarlara cihaza özel "Bildirimler bu cihazda" anahtarı eklenir (iCloud'a eşitlenmez). Varsayılan: iPhone açık, iPad kapalı.
- **Bildirim içeriği zamanlama anında yazılır.** Sabah özetinin metni önceden hesaplanır; veri değişince plan yeniden kurulduğu için içerik güncel kalır. Arka plan yenilemesi gecikirse eski içerikle gelebilir; bu kabul edilen bir risk, özet metni "Ayrıntı için dokun" ile biter.

### 3.2 Saf mantık AjandaCore'a

Windows'ta derleme olmadığı için test edilebilirlik kritik. Aşağıdaki motorlar `Packages/AjandaCore` içinde, platformdan bağımsız yazılır ve Linux CI'da test edilir:

| Motor | Görevi |
| --- | --- |
| `ReminderOffset` | Hatırlatma süreleri, metinleri ("1 saat önce"), saatsiz görev kuralı |
| `RecurrenceRule` | Tekrar kuralı ve "şu aralıkta hangi günler" hesabı |
| `NotificationPlanner` | Görev listesinden sıralı, 64 sınırına uyan bildirim planı |
| `CarryOverPlanner` | Hangi açık işlerin taşınacağı |
| `QuickEntryParser` (genişler) | "yarın 9:00 toplantı !! #iş" gibi girişleri çözer |
| `BridgeAdvisor` | Tatil öncesi köprü önerileri |
| `SearchMatcher` | Türkçe karakter katlamalı arama (`TurkishText.fold` üzerine) |

Uygulama tarafı (SwiftUI, SwiftData, UserNotifications, EventKit) bu motorları çağıran ince bir katman olur.

### 3.3 Tekrarlayan görevler önceden üretilir

Tekrar kuralı ayrı bir kayıt (`RecurringSeries`) olarak tutulur ve önümüzdeki **60 gün** için gerçek `AgendaItem` kayıtları üretilir. Böylece widget'lar, hafta/ay ekranları, arama ve bildirimler değişmeden çalışır.

- Üretilen görevin kimliği sabittir: `<seriUID>-<YYYY-MM-DD>`. İki cihaz aynı anda üretse bile açılışta yapılan çift temizliği (kurumlardaki `removeDuplicateOrganizations` gibi) fazlalığı siler.
- Tek bir tekrarı silmek seriye "bu gün atlandı" olarak yazılır, tekrar üretilmez.
- Seri düzenlenince yalnızca bugünden sonraki, dokunulmamış (açık ve değiştirilmemiş) kayıtlar yeniden üretilir; geçmiş kayıtlar korunur.

### 3.4 iCloud şema değişiklikleri

Yeni alanlar ve kayıt türleri (`schema.ckdb`'ye eklenecek, hiçbir alan silinmeyecek):

**`AgendaItem`'a eklenecek alanlar**

| Alan | Tip | Varsayılan | Amaç |
| --- | --- | --- | --- |
| `detail` | String | `""` | Görev notu (aramaya dahil) |
| `priority` | Int | `0` | 0 yok, 1 düşük, 2 orta, 3 yüksek |
| `reminderOffsets` | String | `""` | Dakika listesi, ör. `"0,15,60"`. Boş: hatırlatma yok |
| `snoozedUntil` | Date? | nil | Bildirimden ertelendiyse yeni zaman |
| `tagUIDs` | String | `""` | Virgülle ayrılmış etiket kimlikleri |
| `seriesUID` | String? | nil | Tekrarlayan serinin kimliği |
| `calendarEventID` | String? | nil | Takvim etkinliğinden üretildiyse kaynak |
| `completedAt` | Date? | nil | Özet ekranı ve "ne zaman bitti" için |
| `carriedCount` | Int | `0` | Kaç kez otomatik taşındığı (3'ü geçince uyarı) |

**Yeni kayıt türleri**

| Model | Alanlar |
| --- | --- |
| `TagEntry` | `uid`, `name`, `colorHex`, `symbol`, `order`, `createdAt` |
| `SubTask` | `uid`, `parentUID`, `title`, `done`, `order`, `createdAt` |
| `RecurringSeries` | `uid`, `title`, `ruleJSON`, `startISO`, `endISO?`, `minuteOfDay?`, `orgShortName?`, `tagUIDs`, `reminderOffsets`, `priority`, `skippedISOs`, `generatedThroughISO`, `isActive`, `createdAt` |

**Eşitlenmeyen, cihaza özel ayarlar** (App Group `UserDefaults`): bildirimler bu cihazda, sabah/akşam saatleri, varsayılan hatırlatma süreleri, taşıma modu, seçili takvimler, odak filtresi durumu.

**Yayın sırası (önemli):** TestFlight derlemesi canlı (Production) iCloud ortamını kullanıyor. Yeni şema **önce** `CloudKit şeması` iş akışıyla geliştirme ortamına yüklenir, CloudKit Console'dan canlıya alınır, **ondan sonra** derleme TestFlight'a gönderilir. Ters sırada yeni alanlar eşitlenmez.

## 4. Veri modeli taslağı

```swift
@Model final class AgendaItem {
    // ...mevcut alanlar...
    var detail: String = ""
    var priority: Int = 0
    var reminderOffsets: String = ""
    var snoozedUntil: Date?
    var tagUIDs: String = ""
    var seriesUID: String?
    var calendarEventID: String?
    var completedAt: Date?
    var carriedCount: Int = 0
}

@Model final class TagEntry { var uid, name, colorHex, symbol: String; var order: Int; var createdAt: Date }
@Model final class SubTask  { var uid, parentUID, title: String; var done: Bool; var order: Int; var createdAt: Date }
@Model final class RecurringSeries { /* 3.4'teki alanlar */ }
```

`AjanSchema.models` listesine üç yeni tür eklenir. `ItemRow.move(to:)` taşırken alt görevleri, etiketleri, önceliği ve hatırlatmaları da kopyalar.

## 5. Özellik ayrıntıları

### 5.1 Hatırlatıcılar (A)

- Görev düzenleme sayfasında "Hatırlat" bölümü: **Zamanında, 5 dk, 15 dk, 30 dk, 1 saat, 2 saat, 1 gün önce, Özel...** Birden çok seçim yapılabilir (ör. 1 gün önce + 15 dk önce).
- Özel süre: dakika/saat/gün seçici, ya da "belirli tarih ve saatte" (ör. 3 gün önce saat 10:00).
- **Saatsiz görev:** hatırlatma, o günün sabah saatinde (varsayılan 09:00) gönderilir; "1 gün önce" seçilirse bir önceki akşam saatinde.
- **Varsayılan hatırlatma:** Ayarlar'dan "Saatli görevlere otomatik 15 dk önce" gibi bir varsayılan seçilebilir. Hızlı eklemede saat yazılan göreve otomatik uygulanır.
- Satırda küçük zil simgesi ve hatırlatma sayısı görünür.
- Bildirim metni: başlık görev adı; alt satır "09:00 · EGM · 1 saat sonra". Kurum rengi bildirime taşınamaz, kurum kısaltması yazılır.
- Geçmiş saate kurulan hatırlatma sessizce atlanır, satırda uyarı gösterilir.
- Bildirim izni ilk hatırlatma kurulurken istenir (uygulama açılışında değil).

### 5.2 Bildirimden erteleme ve tamamlama (B)

Görev bildiriminin kategorisi (`UNNotificationCategory`) dört düğme taşır:

| Düğme | Davranış |
| --- | --- |
| Tamamla | Görev tamamlanır, uygulama açılmaz, widget yenilenir |
| 10 dk sonra | `snoozedUntil` = şimdi + 10 dk, tek seferlik yeni bildirim |
| 1 saat sonra | Aynı, 1 saat |
| Yarın sabah | Görev yarına taşınır (eski günde "ertelendi" izi), sabah saatinde hatırlatılır |

- Uzun basınca açılan menüde "Özel..." seçeneği uygulamayı erteleme sayfasıyla açar.
- Erteleme süreleri Ayarlar'dan değiştirilebilir.
- Bildirim eylemleri uygulamayı arka planda uyandırır; işleyici `AppDelegate` (`UNUserNotificationCenterDelegate`) olarak eklenir, SwiftData'ya `AjanStore.shared` ile yazar.

### 5.3 Alt görevler ve öncelik (K)

**Öncelik**
- Dört seviye: yok, düşük (!), orta (!!), yüksek (!!!). Satırda başlığın solunda renkli işaret.
- Gün listesinde sıralama: saatliler saate göre kalır; saatsizlerde önce öncelik, sonra elle sıralama (`order`).
- Hızlı eklemede `!`, `!!`, `!!!` yazmak önceliği belirler.
- Widget'larda yüksek öncelikli işler üstte ve işaretli.

**Alt görevler**
- Görev detayında kontrol listesi: ekle, sırala, tikle, sil.
- Satırda ilerleme "2/5" ve ince bir çubuk.
- Son alt görev tiklenince "Görevi de tamamla?" önerisi (sorulmadan tamamlanmaz).
- Hızlı ekleme: satırın altına girintili satırlar alt görev olur (ör. "Kars KOM" altına "- kablo", "- etiket").
- Büyük widget'ta ilerleme gösterilir; alt görev widget'tan tiklenmez (yer yok), görev tiklenebilir.

### 5.4 Etiketler ve renkler (I)

- Varsayılan etiketler: **İş, Kişisel, Ev, Sağlık**; eklenebilir, renk ve SF Symbol seçilebilir.
- Bir göreve birden çok etiket. Kurumla farkı: kurum "kiminle", etiket "ne tür".
- İsteğe bağlı kural: bir kurum eşleşince otomatik "İş" etiketi (Ayarlar'da açık/kapalı).
- Hızlı eklemede `#iş`, `#ev` yazmak etiketi atar (Türkçe katlama ile: `#is` de çalışır).
- **Filtre:** Gün, Hafta, Ay ekranlarının üstünde etiket çipleri; seçim ekranlar arası korunur. Ay ekranındaki yoğunluk noktaları filtreye uyar.
- **Widget filtresi:** Bugün, Sıradaki ve Hafta widget'ları `AppIntentConfiguration`'a geçer; widget düzenlerken etiket seçilir (ör. ana ekranda "İş", ikinci sayfada "Kişisel").
- Özet ekranına etiket bazında tamamlanma dağılımı eklenir.

### 5.5 Tekrarlayan görevler (F)

Desteklenecek kurallar:

| Kural | Örnek |
| --- | --- |
| Her gün / her iş günü | Her iş günü 08:30 mail kontrolü |
| Haftanın seçili günleri | Her pazartesi ve perşembe |
| Her N haftada bir | İki haftada bir cuma |
| Ayın belirli günü | Her ayın 1'i, her ayın 15'i |
| Ayın N. haftanın günü | Her ayın ilk pazartesi |
| Ayın son günü / son iş günü | Ay sonu raporu |
| Her yıl | Doğum günü, sigorta yenileme |

Türkiye'ye özel ekler (Ajan'ın tatil motorunu kullanır):
- **"Tatile denk gelirse":** olduğu gibi bırak / önceki iş gününe al / sonraki iş gününe al.
- **"Yalnızca iş günleri":** hafta sonu ve resmi tatilleri atlar; çalışılan cumartesileri sayar.
- Bitiş: hiç, belirli tarih, N tekrar sonra.

Arayüz: görev detayında "Tekrar" satırı, hazır seçenekler ve "Özel..." sayfası. Seri görevlerde satırda ↻ simgesi. Bir tekrarı düzenlerken "Yalnızca bu / Bu ve sonrakiler" sorusu. Ayarlar'da "Tekrarlayan işler" listesi: duraklat, düzenle, sil.

### 5.6 Sabah özeti (C)

- Ayarlanabilir saat (varsayılan **08:00**). "Yalnızca iş günleri" seçeneği tatil motorunu kullanır; tatilde "Bugün Cumhuriyet Bayramı, iyi tatiller" gibi kısa bir mesaj ya da hiç bildirim.
- İçerik: açık görev sayısı, ilk 3 iş (öncelik sırasıyla), takvimdeki ilk toplantı, dünden kalan iş sayısı.
  Örnek: *"Bugün 5 iş, 2 toplantı. İlk: 09:30 EGM toplantısı. Dünden 2 iş kaldı."*
- Düğmeler: "Dünden kalanları bugüne taşı", "Aç".

### 5.7 Akşam kapanışı (D)

- Ayarlanabilir saat (varsayılan **20:30**), açık/kapalı.
- İçerik: bugün tamamlanan ve açık kalan iş sayısı, yarının ilk işi.
  Örnek: *"Bugün 6 işten 4'ü bitti. 2 iş açık. Yarın 4 iş var, ilki 09:00 BOTAŞ NTP."*
- Düğmeler: "Açıkları yarına taşı", "Gözden geçir" (uygulamada kapanış sayfası açılır).
- **Kapanış sayfası:** bugün açık kalan işler tek listede; her biri için Yarına / Pazartesiye / Tarih seç / İptal. Yarının listesi altta önizleme olarak görünür.
- Bugün hiç görev yoksa bildirim gönderilmez.

### 5.8 Kaçırılan işler (E)

Ayarlar'da üç mod:

| Mod | Davranış |
| --- | --- |
| **Sor** (varsayılan) | Sabah özetinde "Dünden 2 iş kaldı" ve "Taşı" düğmesi; uygulama açılınca Gün ekranının üstünde bir kart |
| Otomatik | İlk açılışta (veya sabah bildirimi işlenirken) açık işler bugüne taşınır |
| Kapalı | Hiçbir şey yapılmaz |

- Taşıma mevcut `move(to:)` mantığıyla: eski günde "ertelendi" izi, yeni günde kopya ("3 Aralık'tan" etiketiyle).
- Geriye bakış: son 7 gün (ayarlanabilir). Hafta sonu ve tatiller atlanır, iş bir sonraki iş gününe taşınır.
- Tekrarlayan görevler taşınmaz (bir sonraki tekrar zaten gelecek); seçenekle değiştirilebilir.
- Bir iş 3 kez taşınırsa kartta "Bu iş 3 gündür taşınıyor: iptal edelim mi, tarih mi verelim?" sorusu.

### 5.9 iPhone Takvim entegrasyonu (G)

Mevcut salt okunur gösterimin üstüne:

1. **Takvim seçimi:** Ayarlar'da hangi takvimlerin görüneceği (iş, kişisel, tatil takvimi kapatılabilir; Ajan zaten Türkiye tatillerini gösteriyor, çift görünmesin).
2. **Gün ekranında zaman çizgisi:** saatli görevler ve takvim etkinlikleri tek listede, saat sırasıyla; etkinlik takvim rengiyle ayrışır.
3. **Hafta ve Ay ekranları:** etkinlik sayısı/noktası, hafta ekranında başlıklar.
4. **Etkinlikten görev:** etkinliğe uzun bas → "Göreve çevir" (hazırlık işi, ör. "EGM toplantısı için sunum"). `calendarEventID` ile bağ kurulur.
5. **Sabah özeti ve widget'lar:** Bugün ve Sıradaki widget'larında sıradaki toplantı. Widget eklentisi EventKit'i uygulamanın verdiği izinle okur; izin yoksa etkinlik bölümü gizlenir.
6. **Çakışma uyarısı:** saatli görev bir toplantıyla çakışıyorsa satırda küçük uyarı.
7. **İsteğe bağlı yazma (varsayılan kapalı):** "Saatli görevleri takvime de ekle" anahtarı, seçilen bir takvime etkinlik oluşturur. Tam erişim izni zaten isteniyor; ek izin gerekmez. Çift bildirim olmaması için takvim etkinliğine alarm eklenmez.

### 5.10 Kilit ekranı ve Kontrol Merkezi hızlı ekleme (H)

- **Kontrol Merkezi ve kilit ekranı düğmesi:** iki kontrol sunulur:
  - "Görev ekle (sor)": `AddTaskIntent`'i çalıştırır, sistem "Ne ekleyeyim?" diye metin ister, uygulama açılmaz.
  - "Ajan'ı aç ve ekle": bugünkü davranış (yedek seçenek).
  - Kontrol düğmesinden parametre isteyen intent'in cihazda uygulama açmadan çalıştığı ilk derlemede doğrulanacak; çalışmazsa ikinci seçenek varsayılan olur.
- **Eylem düğmesi:** Kısayollar'da "Görev ekle" zaten var; KURULUM.md'ye eylem düğmesine atama adımı eklenir.
- **Kilit ekranı widget'ı:** dikdörtgen widget'ın yanına "+" düğmeli küçük daire widget'ı.
- **Doğal dil ayrıştırıcı** (`QuickEntryParser` genişler, AjandaCore'da test edilir):

| Yazılan | Sonuç |
| --- | --- |
| `yarın 9:00 BOTAŞ toplantı` | Yarın, 09:00, kurum BOTAŞ |
| `pazartesi Kars KOM !!` | Gelecek pazartesi, orta öncelik |
| `15 aralık sigorta #kişisel` | 15 Aralık, etiket Kişisel |
| `cuma 14:00 sunum @1s` | Cuma 14:00, 1 saat önce hatırlat |
| `her pazartesi haftalık rapor` | Tekrarlayan seri (her pazartesi) |
| `KOM: Kars, Ardahan` | Bugünkü toplu giriş davranışı korunur |

  Ekleme alanının altında canlı önizleme çipleri ("Yarın · 09:00 · BOTAŞ · 1 sa önce"); yanlış anlaşılan kısım çipe dokunarak düzeltilir.
- Siri: "Ajan'a yarın 9'da toplantı ekle" aynı ayrıştırıcıyı kullanır.

### 5.11 Arama (J)

- Yeni "Ara" sekmesi (iOS 26 sekme çubuğundaki ayrık arama sekmesi, `Tab(role: .search)`).
- Kapsam: görev başlıkları, görev notları, alt görevler, gün notları, taranmış sayfa metinleri (OCR, zaten kayıtlı).
- Türkçe katlama: "ışık" ile "isik", "BOTAŞ" ile "botas" eşleşir.
- Filtreler: etiket, kurum, durum (açık/tamamlandı), tarih aralığı (bu ay, son 3 ay, tümü).
- Sonuçlar güne göre gruplu; dokununca o güne gider ve satır vurgulanır.
- Son aramalar ve hazır aramalar ("Açık kalan tüm işler", "Bu hafta yüksek öncelikli").
- Veri küçük olduğu için (yılda birkaç bin kayıt) arama bellekte yapılır; ayrı dizin gerekmez. Ölçülüp yavaşsa denormalize arama alanı eklenir.
- **Spotlight (bonus):** görevler `IndexedEntity` ile iOS aramasında çıkar. Zaman kalırsa yapılır.

### 5.12 Odak modu bağı (L)

- `SetFocusFilterIntent` ile Ajan, iOS Ayarlar > Odak > İş > Filtreler listesinde görünür.
- Filtre ayarı: gösterilecek etiketler (ör. İş odağında "İş"; Kişisel odakta "Kişisel, Ev").
- Etkisi:
  - Widget'lar yalnızca seçili etiketlerin görevlerini gösterir (etiketsiz görevler ayarla dahil/hariç).
  - Bildirimler: filtre dışı görev hatırlatmaları odakta susturulur (`filterCriteria` ile). Sabah ve akşam özetleri filtreye göre sayılır.
  - Uygulamada üstte "İş odağı açık" çipi, dokununca geçici olarak tümünü gösterir.
- Odak değişince widget'lar anında yenilenir.

### 5.13 İzin hatırlatmaları ve köprü önerileri (M)

**Kalan izin uyarısı**
- Ajan'daki kural yenilemenin 5 Mart'ta olması ve iznin devretmesi. Bu yüzden uyarı yenileme tarihine bağlanır: yenilemeden **60 ve 14 gün önce** "5 Mart'ta 20 gün eklenecek; şu an 12 gün bakiyen var, 3 günü planlı."
- İsteğe bağlı "devir sınırı" ayarı (varsayılan kapalı): kurumda devir sınırı varsa (ör. en fazla 2 yıllık izin birikir), sınırı aşacak bakiye için "X gün yanabilir" uyarısı.
- Ayrıca 31 Aralık öncesi isteğe bağlı "Yılı kapatmadan izin planı yapmak ister misin?" hatırlatması.

**Köprü önerileri** (`BridgeAdvisor`, AjandaCore)
- Önümüzdeki 12 ayda, resmi tatil ile hafta sonu arasında kalan 1-2 iş gününü bulur, en verimliden sıralar.
  Örnek: *"Tatil perşembe. Cuma 1 gün izinle 4 gün tatil."* veya *"Kurban Bayramı: 2 gün izinle 9 gün tatil."*
- Arife yarım günleri 0,5 sayılır; çalışılan cumartesiler hesaba katılır (`LeaveCalculator.totalDaysOff` ve `chargeableDays` kullanılır).
- İzin ekranında "Köprü fırsatları" kartı; "Planla" düğmesi planlı izin kaydı açar ve bakiyeyi anında gösterir.
- Bildirim: fırsattan **30 gün önce** (izin dilekçesi için zaman olsun) bir kez. Zaten izin girilmişse gönderilmez.
- Tahmini bayram tarihlerinde (veri dosyası dışı yıllar) öneri "tahmini" etiketi taşır.

## 6. Ekran ve ayar değişiklikleri

**Yeni / değişen ekranlar**
- **Görev detayı** (yeni sayfa): başlık, not, gün, saat, hatırlatmalar, tekrar, öncelik, etiketler, kurum, alt görevler. Satıra dokunmak bugünkü gibi tamamlar; detay için satırın sağındaki "i" ya da uzun basma.
- **Gün ekranı:** etiket çipleri, kaçırılan işler kartı, zaman çizgisi (takvim), öncelik ve ilerleme göstergeleri, doğal dil önizlemesi.
- **Hafta / Ay:** etiket filtresi, takvim etkinlikleri.
- **İzin:** köprü fırsatları kartı.
- **Ara** sekmesi (yeni).
- **Akşam kapanışı** sayfası (yeni).

**Ayarlar'a eklenecek bölümler**
- *Bildirimler:* bu cihazda açık/kapalı, varsayılan hatırlatma, erteleme süreleri, saatsiz görev hatırlatma saati.
- *Gün ritmi:* sabah özeti (saat, iş günleri), akşam kapanışı (saat), kaçırılan işler modu ve geriye bakış.
- *Etiketler:* liste, düzenleyici, kurum → etiket kuralı.
- *Tekrarlayan işler:* seri listesi.
- *Takvim:* görünecek takvimler, takvime yazma anahtarı ve hedef takvim.
- *İzin:* yenileme uyarısı, devir sınırı, köprü bildirimi.

## 7. Widget güncellemeleri

| Widget | Değişiklik |
| --- | --- |
| Bugün, Sıradaki | Etiket filtresi (widget ayarı), öncelik işareti, alt görev ilerlemesi, sıradaki toplantı |
| Hafta | Etiket filtresi, etkinlik sayısı |
| Ay | Filtreye uyan yoğunluk |
| Kilit ekranı | Sıradaki hatırlatma saati; yeni "+" daire widget'ı |
| İzin | En yakın köprü fırsatı satırı |
| Kontrol Merkezi | "Görev ekle (sor)" kontrolü eklenir |

Tüm görev widget'ları aktif odak filtresine uyar. `ToggleItemIntent` görev tamamlanınca o görevin bekleyen bildirimlerini de kaldırır.

## 8. Uygulama sırası

Selim'in isteği doğrultusunda her şey **tek TestFlight derlemesi** olarak çıkar. Geliştirme `main` dışındaki bir dalda yapılır; iOS iş akışı her push'ta derlediği için her adım derleme kontrolünden geçer, TestFlight'a yalnızca son birleştirmede gider.

| Adım | İçerik | Bağımlılık |
| --- | --- | --- |
| **5.0 Temel** | Model alanları, yeni modeller, `schema.ckdb`, yedek v2, `AjandaCore` motor iskeletleri ve testleri | - |
| **5.1 Görev detayı, öncelik, alt görevler** | Detay sayfası, `SubTask`, öncelik sıralaması, taşımada kopyalama | 5.0 |
| **5.2 Etiketler ve filtre** | `TagEntry`, düzenleyici, çipler, ekran filtreleri | 5.0 |
| **5.3 Bildirim altyapısı ve hatırlatıcılar** | `NotificationPlanner`, izin isteği, AppDelegate, hatırlatma seçici, cihaz anahtarı | 5.1 |
| **5.4 Erteleme ve bildirim eylemleri** | Kategori, düğmeler, arka plan işleyici | 5.3 |
| **5.5 Tekrarlayan görevler** | `RecurrenceRule`, seri üretimi, çift temizliği, arayüz | 5.0, 5.3 |
| **5.6 Gün ritmi** | Sabah özeti, akşam kapanışı, kaçırılan işler, kapanış sayfası, `BGAppRefreshTask` | 5.3, 5.5 |
| **5.7 Takvim** | Takvim seçimi, zaman çizgisi, hafta/ay, göreve çevirme, yazma | 5.1 |
| **5.8 Hızlı ekleme** | Doğal dil ayrıştırıcı, önizleme çipleri, kontroller, kilit ekranı widget'ı | 5.1, 5.2, 5.3, 5.5 |
| **5.9 Arama** | Ara sekmesi, filtreler, (Spotlight) | 5.1, 5.2 |
| **5.10 Odak modu** | `SetFocusFilterIntent`, widget ve bildirim filtresi | 5.2, 5.3 |
| **5.11 İzin** | `BridgeAdvisor`, kart, bildirimler | 5.3 |
| **5.12 Widget'lar** | 7. bölümdeki tüm değişiklikler | 5.2, 5.7, 5.10 |
| **5.13 Sürüm** | Şema canlıya, sürüm 0.5.0, TestFlight, cihaz testleri | Hepsi |

## 9. Test planı

**Otomatik (Linux CI, `swift test`)**
- `RecurrenceRule`: ay sonu (28/29/30/31), artık yıl, "ayın son iş günü", tatile denk gelme kaydırması, bitiş sayısı, atlanan günler.
- `NotificationPlanner`: 64 sınırı, sıralama, saatsiz görev kuralı, geçmiş tarih eleme, ertelenmiş görev, iş günü dışı sabah özeti.
- `CarryOverPlanner`: hafta sonu atlama, tekrarlayanların hariç tutulması, geriye bakış sınırı.
- `QuickEntryParser`: 5.10'daki tablo ve mevcut testlerin hepsi (geri uyum).
- `BridgeAdvisor`: 2027 tatilleri için beklenen köprüler (ör. 1 Mayıs, 19 Mayıs, bayram birleşimleri), arife yarım günü.
- `SearchMatcher`: Türkçe katlama.

**Elle (cihazda, TestFlight öncesi kontrol listesi)**
- [ ] Hatırlatma zamanında geliyor; birden çok hatırlatma ayrı ayrı geliyor.
- [ ] Bildirimden Tamamla / 10 dk / Yarın sabah uygulama kapalıyken çalışıyor.
- [ ] Widget'tan tamamlanan görevin hatırlatması gelmiyor.
- [ ] iPad'de "Bildirimler bu cihazda" kapalıyken iPad ötmüyor, iPhone ötüyor.
- [ ] iPad'de eklenen görevin hatırlatması iPhone'da kuruluyor (iCloud üzerinden).
- [ ] Sabah özeti tatil gününde ayara göre davranıyor.
- [ ] Kaçırılan işler "Sor" modunda kart ve bildirim düğmesiyle taşınıyor.
- [ ] Tekrarlayan seri iki cihazda çift kayıt üretmiyor.
- [ ] Kontrol Merkezi "Görev ekle (sor)" uygulamayı açmadan ekliyor.
- [ ] İş odağında widget yalnızca İş etiketlerini gösteriyor.
- [ ] Eski (v1) yedek yeni sürüme sorunsuz yükleniyor; v2 yedek tüm yeni alanları taşıyor.
- [ ] Faz 4 verisi (iCloud) güncelleme sonrası kayıpsız.

## 10. Riskler ve önlemler

| Risk | Önlem |
| --- | --- |
| Şema canlıya alınmadan derleme çıkarsa yeni alanlar eşitlenmez | 8. bölümdeki sıra; sürüm adımında kontrol maddesi |
| 64 bildirim sınırı | Planlayıcı en yakınları önceliklendirir, sınır testi var |
| Arka plan yenilemesi iOS'un keyfine bağlı | Plan her uygulama açılışında ve veri değişiminde de kurulur; özet metni kısa ve "dokun" yönlendirmeli |
| İki cihazda tekrar üretimi çift kayıt | Sabit kimlik + açılışta çift temizliği |
| Kontrolden metin isteme cihazda beklenen gibi çalışmayabilir | "Ajan'ı aç ve ekle" yedeği zaten var |
| Tek büyük derleme, hata ayıklaması uzun sürebilir | Her adım dalda CI'dan derlenir; istenirse ara bir dahili TestFlight derlemesi alınabilir |
| Doğal dil yanlış anlama | Canlı önizleme çipleri, düzeltilebilir; mevcut toplu giriş davranışı korunur |

## 11. Karar bekleyen konular

Plan aşağıdaki varsayılanlarla ilerler; Selim farklı isterse kolayca değişir:

1. Sabah özeti **08:00**, akşam kapanışı **20:30**.
2. Kaçırılan işler varsayılan modu **Sor**.
3. iPad'de bildirimler varsayılan **kapalı**.
4. Öncelik **4 seviye** (yok, !, !!, !!!).
5. Görevlerin iPhone Takvim'e yazılması varsayılan **kapalı**.
6. Varsayılan etiketler: **İş, Kişisel, Ev, Sağlık**.
7. Köprü bildirimi fırsattan **30 gün önce**.
8. Kurumda izin devir sınırı var mı? (Varsa sayı girilecek; yoksa uyarı kapalı kalır.)

## 12. Sonraki fazlara bırakılanlar

- Konum tabanlı hatırlatma (pil kaygısıyla kapsam dışı; ileride yalnızca "bölgeye girince" türü, sürekli takip olmadan düşünülebilir).
- Apple Watch.
- Kağıt ajanda el yazısını göreve çevirme.
- Paylaşılan listeler (iCloud paylaşımı).
