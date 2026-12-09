# Faz 7 Çalışma Planı: Kurum Dosyası, İş Kaydı, Masraf ve Kişisel Takip

> Durum: Plan (henüz uygulanmadı) · Hazırlanma: 9 Aralık 2026
> Ön koşul: Faz 6 (0.6.0) yayında. Hedef sürüm: **0.7.0**, tek TestFlight derlemesi.

## 1. Özet

Faz 0-6 ile Ajan iyi bir ajanda oldu. Faz 7, Selim'in asıl işi olan **saha ve kurum işini** ve kağıt ajandada zaten tuttuğu **kişisel kayıtları** uygulamaya taşır:

| # | Özellik | Kısa açıklama |
| --- | --- | --- |
| A | Kurum dosyası | Her kurumun sayfası: muhataplar, adresler, cihaz/devre bilgileri, erişim notları, geçmiş işler |
| B | İş kaydı | Görev bitirirken kısa form: yapılan iş, süre, malzeme, fotoğraf |
| C | Faaliyet raporu | İş kayıtlarından aylık (ya da seçilen aralık) faaliyet raporu PDF'i |
| D | Masraf ve harcırah | Yol, yemek, konaklama giderleri, fiş fotoğrafı, aylık masraf dökümü |
| E | Doğum günleri ve özel günler | Rehberden ya da elle; yaş/yıl sayısı, önceden hatırlatma |
| F | Fatura ve abonelikler | Son ödeme günleri, tutar, "ödendi" işareti, aylık toplam |
| G | Araç takibi | Muayene, sigorta, kasko, MTV, bakım, egzoz tarihleri |

**Kapsam dışı (Selim istemedi):** Yapay zekâ özellikleri, ekip/iCloud paylaşımı, Canlı Etkinlik.

## 2. Mevcut durumdan çıkan tespitler

- **Kurumlar** (`OrgEntry`, `Organization`): Yalnızca ad, kısaltma ve renk tutuluyor. Görev başlığının ilk kelimesinden kurum eşleşiyor (`OrganizationMatcher`). Kurum dosyası bu kaydı **büyütmez**, yanına bağlı kayıtlar ekler (`orgShortName` bağı).
- **Faz 6'dan gelenler:** Görevde kişi/adres/ek (`AgendaItem` alanları, `TaskAttachment`), kurum raporu, mesai takibi, Face ID kilidi, otomatik yedek. Faz 7 bunların üstüne kurulur; özellikle ek altyapısı iş kaydı fotoğrafları ve fişler için aynen kullanılır.
- **Tekrar motoru** (`RecurrenceRule`): `yearly`, `monthlyDay` ve hafta sonuna denk gelirse önceki/sonraki iş gününe kaydırma zaten var. Faturalar ve araç tarihleri bunu kullanır, yeni tekrar mantığı yazılmaz.
- **Bildirim planı** (`NotificationPlanner`, 64 sınırı): Doğum günü, fatura ve araç hatırlatmaları planlayıcıya yeni bir tür olarak girer; günlük en fazla tek "kişisel hatırlatma özeti" bildirimiyle sınır korunur (3.3).
- **iCloud şeması:** Kural aynı, yalnızca ekleme.

## 3. Mimari kararlar

### 3.1 Kişisel kayıtlar görev değil, ayrı tür

Doğum günü, fatura ve araç tarihleri `AgendaItem` olarak değil, kendi kayıtlarında (`PersonalDate`, `Bill`, `VehicleDate`) tutulur. Gün/hafta/ay ekranlarında ve widget'larda **ayrı bir şerit** olarak gösterilir ("🎂 Ayşe 34 yaşında", "💡 Elektrik faturası son gün"). Böylece görev sayıları, tamamlama oranı, kurum raporu ve taşıma mantığı bozulmaz.

İstenirse herhangi bir kişisel kayıttan tek dokunuşla görev açılabilir ("Hediye al", "Faturayı öde").

### 3.2 Saf mantık AjandaCore'da

| Motor | Görevi |
| --- | --- |
| `PersonalCalendar` | Verilen aralıkta hangi doğum günü/fatura/araç tarihi düşüyor, yaş ve yıl hesabı, 29 Şubat kuralı |
| `ExpenseLedger` | Masraf toplamları, kategori ve kurum kırılımı, harcırah günü hesabı |
| `WorkLogSummary` | İş kayıtlarından faaliyet raporu satırları, süre toplamları |

Linux CI'da (`core-tests.yml`) test edilir.

### 3.3 Hatırlatmalar tek özet bildirimde

Her doğum günü ve fatura için ayrı bildirim 64 sınırını hızla doldurur. Bu yüzden kişisel hatırlatmalar o günün **sabah özetine** (Faz 5) eklenir; sabah özeti kapalıysa saat 09:00'da tek bir "Bugün: Ayşe'nin doğum günü, internet faturası son gün" bildirimi gelir. Yalnızca "önceden hatırlat" (ör. 3 gün önce) seçilen kayıtlar kendi bildirimini alır.

### 3.4 Hassas bilgi

Kurum dosyasındaki erişim notları (IP, kullanıcı adı, devre numarası gibi) hassastır:

- Kurum dosyasında "Gizli not" alanı Face ID açık olmasa bile **her açılışta** Face ID/şifre ister.
- Gizli notlar Spotlight'a ve widget'a **girmez**, kurum raporu PDF'ine yazılmaz.
- Şifre saklamak için değildir; ayarlarda ve alanın altında "Şifreleri burada değil, Parolalar uygulamasında tut" uyarısı.

## 4. Veri modeli

Yeni kayıt türleri (hepsi metin kimlikle bağlı, yalnızca ekleme):

| Model | Alanlar | Özellik |
| --- | --- | --- |
| `OrgContact` | `uid`, `orgShortName`, `name`, `role`, `phone`, `email`, `note`, `order` | A |
| `OrgSite` | `uid`, `orgShortName`, `name` ("Ankara merkez"), `address`, `latitude?`, `longitude?`, `note` | A |
| `OrgAsset` | `uid`, `orgShortName`, `siteUID?`, `kindRaw` (cihaz / devre / hat / diğer), `name`, `identifier` (seri no, devre no), `detail` | A |
| `OrgNote` | `uid`, `orgShortName`, `text`, `isSecret`, `updatedAt` | A |
| `WorkLog` | `uid`, `itemUID`, `orgShortName?`, `dayISO`, `summary`, `minutes`, `materials`, `siteUID?`, `assetUIDs`, `createdAt` | B |
| `Expense` | `uid`, `dayISO`, `categoryRaw`, `amountKurus` (tam sayı), `currency`, `note`, `orgShortName?`, `itemUID?`, `isReimbursable`, `reimbursed` | D |
| `PersonalDate` | `uid`, `kindRaw` (doğum günü / yıldönümü / anma / diğer), `name`, `month`, `day`, `year?`, `contactName?`, `remindDaysBefore`, `note` | E |
| `Bill` | `uid`, `name`, `categoryRaw`, `ruleJSON` (`RecurrenceRule`), `amountKurus?`, `isAutoPay`, `remindDaysBefore`, `isActive` | F |
| `BillPayment` | `uid`, `billUID`, `dueISO`, `paidISO?`, `amountKurus?` | F |
| `Vehicle` | `uid`, `name`, `plate`, `note` | G |
| `VehicleDate` | `uid`, `vehicleUID`, `kindRaw` (muayene / trafik sigortası / kasko / MTV / bakım / egzoz / diğer), `dueISO`, `ruleJSON?`, `remindDaysBefore`, `doneISO?`, `note` | G |

- Ekler (fotoğraf, fiş) Faz 6'daki `TaskAttachment`'ı kullanır; `parentUID` artık görev, iş kaydı ya da masraf olabilir (`parentKindRaw` alanı eklenir, varsayılan "görev").
- Para **kuruş olarak tam sayı** tutulur (kayan nokta yuvarlama hatası olmasın).
- Yedek biçimi **v4**: tüm yeni kayıtlar; v1-v3 okunmaya devam eder.

## 5. Özellik ayrıntıları

### 5.1 Kurum dosyası (A)

- Ayarlar > Kurumlar listesi yerine yeni **Kurumlar** ekranı (Özet ekranından ve görev ayrıntısındaki kurum çipinden de açılır).
- Kurum sayfası bölümleri:
  1. **Muhataplar:** ad, görev ("Bilgi İşlem şefi"), telefon, e-posta. Ara/Mesaj/WhatsApp düğmeleri (Faz 6 ile aynı). Rehberden içe aktarma.
  2. **Yerleşkeler:** her biri adresli; Haritalar'da yol tarifi.
  3. **Cihaz ve devreler:** ad, seri/devre no, hangi yerleşkede, açıklama. Uzun basınca numarayı kopyala.
  4. **Notlar:** serbest notlar; "Gizli not" Face ID ister (3.4).
  5. **Geçmiş işler:** o kurumun tüm görevleri ve iş kayıtları, en yeniden eskiye; aramalı.
  6. **Masraflar:** o kuruma bağlı giderlerin toplamı.
- Görev ayrıntısında kurum seçiliyse: muhatap, yerleşke ve cihaz seçiciler gelir (görevin kişisi/adresi bunlardan doldurulabilir).
- Arama ve Spotlight: muhatap, yerleşke ve cihaz adları/numaraları aranabilir (gizli notlar hariç).

### 5.2 İş kaydı (B)

- Kurumlu bir görev tamamlanınca alt tarafta küçük bir öneri: "İş kaydı ekle?" (Ayarlardan: her zaman sor / yalnızca kurumlu görevlerde / hiç sorma). Widget'tan tamamlanan görevler için uygulama açılınca "2 iş kaydı eksik" kartı.
- Form (hepsi isteğe bağlı, 10 saniyede doldurulacak kadar kısa):
  - **Yapılan iş** (çok satırlı, son kullanılan cümleler öneri olarak)
  - **Süre** (hızlı düğmeler: 30 dk, 1 sa, 2 sa, yarım gün, tam gün)
  - **Yerleşke ve cihaz** (kurum dosyasından)
  - **Kullanılan malzeme** (serbest metin, satır satır)
  - **Fotoğraf** (önce/sonra, Faz 6 ek altyapısı)
- İş kaydı görevi değiştirmez; görev ayrıntısında "İş kaydı" bölümü olarak görünür.
- Süre girilen iş kaydı mesai dışı saatteyse (ör. 18:00 sonrası, hafta sonu) "Fazla mesai olarak da ekle?" önerisi (Faz 6 mesai takibi).

### 5.3 Faaliyet raporu (C)

- Özet ekranında "Faaliyet raporu": aralık (ay varsayılan), kurum filtresi (tümü / tek kurum), etiket filtresi.
- PDF içeriği:
  - Başlık: ad soyad, unvan (Ayarlar'da bir kez girilir), dönem
  - Özet tablo: kuruma göre iş sayısı ve toplam süre
  - Satırlar: tarih, kurum, yerleşke, yapılan iş, süre, malzeme
  - İsteğe bağlı: fotoğraflar ek sayfada küçük boyda
- Ayrıca **CSV/Excel** çıktısı (Excel'de açılır, kurum formatına çevrilebilir).
- Ay sonunda (ayın son iş günü 17:00) "Faaliyet raporun hazır" bildirimi, ayardan kapatılabilir.

### 5.4 Masraf ve harcırah (D)

- Gün ekranında ve görev ayrıntısında "Masraf ekle": tutar, kategori (yol/yakıt, toplu taşıma, taksi, yemek, konaklama, otopark/köprü-otoyol, malzeme, diğer), not, kurum, fiş fotoğrafı.
- Fiş fotoğrafından **tutar ve tarih önerisi**: cihazdaki metin tanıma (Vision, Faz 2'deki tarama ile aynı) ile "TOPLAM" satırı okunur; kullanıcı onaylar. Yapay zekâ değil, düz metin tanıma.
- "Geri ödenecek" işareti ve "ödendi" takibi: "Bekleyen geri ödeme: 1.240 TL".
- **Harcırah:** Şehir dışı görev günleri işaretlenir ("Görevli: Kars, 3 gün"); gün sayısı ve ayarlanan günlük tutarla harcırah hesaplanır. Kurallar kurumdan kuruma değiştiği için yalnızca gün × tutar; tutar ayarlardan.
- Masraf ekranı (Özet altında): aylık toplam, kategori ve kurum kırılımı, grafik.
- PDF masraf dökümü: tarih, kategori, açıklama, tutar, fiş küçük resimleri; toplam ve geri ödenecek toplam. CSV çıktısı da var.

### 5.5 Doğum günleri ve özel günler (E)

- Yeni **Kişisel** ekranı (Ayarlar'dan ya da Özet'ten; sekme çubuğu kalabalıklaşmasın diye ayrı sekme değil). Üç bölüm: Özel günler, Faturalar, Araçlar.
- Özel gün ekleme: elle (ad, gün, ay, isteğe bağlı yıl) ya da **rehberden doğum günlerini içe aktar** (rehber izni yalnızca bu düğmede istenir, seçilenler aktarılır).
- Türler: doğum günü, evlilik yıldönümü, anma günü, diğer.
- Gün ekranında üstte şerit: "🎂 Ayşe bugün 34 yaşında" (yıl biliniyorsa). Dokununca Ara/Mesaj/WhatsApp (kişi bağlıysa).
- Hatırlatma: o günün sabah özetinde; isteğe bağlı "3 gün önce" (hediye için).
- 29 Şubat doğumlular artık olmayan yıllarda 28 Şubat'ta gösterilir.
- Ay ekranında ve ay widget'ında küçük işaret.

### 5.6 Fatura ve abonelikler (F)

- Fatura ekleme: ad (Elektrik, Su, Doğalgaz, İnternet, Telefon, Kira, Aidat, Netflix...), kategori, son ödeme günü kuralı (her ayın 15'i, iki ayda bir, yıllık...; mevcut `RecurrenceRule`, hafta sonuna denk gelirse sonraki iş günü), yaklaşık tutar, otomatik ödeme mi.
- Gün ekranında son ödeme günü şeridi: "💡 Elektrik faturası son gün" + **Ödendi** düğmesi (tutar sorulur, önceki ayınki önerilir).
- Otomatik ödemeli faturalar hatırlatma yerine yalnızca bilgi olarak gösterilir.
- Ödenmemiş ve günü geçmiş fatura kırmızı kalır, ertesi günlerin şeridinde "gecikti" olarak görünür (kaçırılan iş gibi).
- Kişisel ekranında: bu ayın faturaları (ödendi/bekliyor), aylık sabit gider toplamı, abonelikler toplamı ("Aboneliklerin ayda 640 TL").
- Fatura geçmişi: her ödemenin tutarı; yıllık grafik ("Doğalgaz kışın ne kadar artıyor").

### 5.7 Araç takibi (G)

- Araç ekleme: ad ("Egea"), plaka. Birden çok araç olabilir.
- Tarih türleri ve varsayılan tekrarları:
  - **Muayene** (2 yılda bir), **trafik sigortası** (yıllık), **kasko** (yıllık), **egzoz emisyon** (2 yılda bir), **bakım** (yıllık ya da km bazlı not), **MTV** (Ocak ve Temmuz, son gün ayın son iş günü), **diğer**.
- Hatırlatma varsayılanları: muayene ve sigorta **30 gün ve 7 gün önce**, MTV 7 gün önce. Bunlar kendi bildirimini alır (sayıca az).
- "Yapıldı" işaretlenince bir sonraki tarih kurala göre otomatik açılır; tarih değiştirilebilir (muayene erken yapıldıysa).
- Masraf bağlantısı: "Yapıldı" derken tutar girilirse masraflara (kategori: araç) eklenir.
- Kişisel ekranında araç kartı: yaklaşan ilk tarih büyük, diğerleri altında.

## 6. Ekran ve ayar değişiklikleri

- **Kurumlar** ekranı (Ayarlar'daki kurum listesinin yerine, kurum düzenleyici bunun içine taşınır).
- **Kişisel** ekranı: Özel günler, Faturalar, Araçlar.
- Gün/hafta/ay ekranları ve widget'lar: kişisel şerit (açılıp kapatılabilir: "Kişisel kayıtları ajandada göster").
- Görev ayrıntısı: İş kaydı bölümü, Masraf ekle, kurumdan muhatap/yerleşke/cihaz seçimi.
- Özet ekranı: Faaliyet raporu, Masraflar.
- Ayarlar: ad soyad ve unvan (raporlar için), iş kaydı sorma tercihi, harcırah günlük tutarı, para birimi (varsayılan TL), kişisel hatırlatma saati.

## 7. Widget güncellemeleri

- Bugün ve Sıradaki widget'larında kişisel şerit tek satır (doğum günü/fatura/araç).
- Yaklaşanlar widget'ı (`UpcomingWidget`): yaklaşan fatura ve araç tarihleri de listelenir.
- Yeni küçük widget **"Bu ay"**: ödenmemiş fatura sayısı, bu ayki masraf toplamı, bekleyen geri ödeme. (Tutar gösterimi widget ayarından kapatılabilir.)

## 8. Uygulama sırası

1. AjandaCore: `PersonalCalendar`, `ExpenseLedger`, `WorkLogSummary` ve testleri.
2. Modeller, `TaskAttachment.parentKindRaw`; **CloudKit şemasını canlıya al**.
3. Kişisel ekranı: özel günler, faturalar, araçlar (Selim'in en çok istediği, önce bu).
4. Kişisel şerit (gün/hafta/ay), sabah özeti ve bildirim planına ekleme.
5. Kurum dosyası ekranı, görev ayrıntısında muhatap/yerleşke/cihaz seçimi.
6. İş kaydı formu ve tamamlama önerisi.
7. Faaliyet raporu PDF ve CSV.
8. Masraf, fiş metin tanıma, harcırah, masraf PDF/CSV.
9. Widget güncellemeleri.
10. Spotlight'a yeni kayıtlar, yedek v4.
11. Sürüm 0.7.0, tek TestFlight derlemesi.

## 9. Test planı

AjandaCore birim testleri: doğum günü yaş hesabı ve 29 Şubat, fatura son gününün hafta sonu/tatil kaydırması, MTV ayın son iş günü, masraf toplamları (kuruş hassasiyeti), harcırah gün sayısı, faaliyet raporu süre toplamı.

Cihazda kontrol listesi:

- [ ] Rehberden doğum günü içe aktarma yalnızca seçilenleri ekliyor; izin verilmezse elle ekleme çalışıyor.
- [ ] Doğum günü sabah özetinde ve gün şeridinde; yaş doğru.
- [ ] Fatura hafta sonuna düşünce pazartesi gösteriliyor; "Ödendi" tutarı kaydediyor; ödenmeyen fatura ertesi gün "gecikti".
- [ ] Araç muayenesi "yapıldı" deyince 2 yıl sonrası açılıyor; 30 ve 7 gün önce bildirim geliyor.
- [ ] Kurum dosyasında gizli not Face ID istiyor (genel kilit kapalıyken bile); Spotlight'ta ve PDF'te çıkmıyor.
- [ ] Kurumlu görev tamamlanınca iş kaydı önerisi geliyor; ayardan kapatılınca gelmiyor.
- [ ] Faaliyet raporu PDF'i ve CSV'si doğru ay ve kurumla; CSV Excel'de Türkçe karakterleri bozmadan açılıyor.
- [ ] Fişten tutar önerisi en az birkaç gerçek fişte doğru; yanlışsa düzeltilebiliyor.
- [ ] Masraf PDF toplamı kuruşu kuruşuna doğru.
- [ ] Kişisel şerit kapatılınca ekranlardan ve widget'tan kalkıyor.
- [ ] 64 bildirim sınırı aşılmıyor (çok sayıda doğum günü ve fatura ile).
- [ ] v3 yedek yükleniyor; v4 yedek tüm yeni kayıtları taşıyor; Faz 6 verisi kayıpsız.

## 10. Riskler ve önlemler

| Risk | Önlem |
| --- | --- |
| Kapsam büyük, tek sürüm uzar | Kişisel taraf (E-G) önce; istenirse 0.7.0 kişisel, 0.7.1 kurum/iş/masraf olarak ikiye bölünebilir |
| Kurum dosyasına şifre yazılması | Gizli not Face ID ister, uyarı metni, Spotlight/widget/PDF dışı |
| Bildirim sınırı | Kişisel hatırlatmalar sabah özetinde toplanır |
| Fiş metin tanıma yanlış tutar okur | Yalnızca öneri, kullanıcı onaylar |
| Para hesabında yuvarlama | Kuruş olarak tam sayı |
| Kişisel kayıtlar görev istatistiklerini bozar | Ayrı kayıt türü, ayrı şerit (3.1) |
| Widget'ta tutarların görünmesi | Widget ayarından gizlenebilir |

## 11. Karar bekleyen konular

Plan aşağıdaki varsayılanlarla ilerler; Selim farklı isterse değişir:

1. Kişisel kayıtlar ayrı sekme değil, **Kişisel** ekranı (Özet ve Ayarlar'dan). Sekme isterse eklenir.
2. Kişisel hatırlatmalar **sabah özetinde**; sabah özeti kapalıysa **09:00** tek bildirim.
3. Araç: muayene/sigorta **30 ve 7 gün önce**, MTV **7 gün önce**.
4. İş kaydı önerisi **yalnızca kurumlu görevlerde**.
5. Faaliyet raporu bildirimi **ayın son iş günü 17:00**.
6. Harcırah günlük tutarı: Selim girecek (kuruma göre değişiyor).
7. Faaliyet raporu için kurumun belirli bir formatı var mı? Varsa örnek bir rapor paylaşılırsa PDF ona benzetilir.
8. Kapsam tek sürüm mü (0.7.0), iki parça mı (0.7.0 kişisel + 0.7.1 iş)?

## 12. Sonraki fazlara bırakılanlar

- Apple Watch, konum tabanlı hatırlatma (Faz 5'ten).
- Kağıt ajanda el yazısını göreve çevirme (yapay zekâ istenmediği için rafta).
- iPad'e özel iki sütunlu düzen (gerçek iPad ile).
