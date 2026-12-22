# Faz 8 (0.8.0): Paylaş menüsü, cevap bekleyenler, bitiş tarihleri, yıl özeti

> Hazırlanma: 22 Aralık 2026. Yayın öncesi adımlar: [KURULUM.md](../KURULUM.md), "Sürüm 0.8.0 öncesi".

| Özellik | Kararlar |
| --- | --- |
| Paylaş menüsünden görev | `AjanShare` eklentisi, düz metin ve bağlantı alır. İlk satır başlık, tamamı not olur; metindeki gün ve saat yalnızca öneridir. Göreve dosya ve fotoğraf eklemez. |
| Cevap bekliyorum | Yeni görev durumu (`waiting`). Açık listeye, özetlere, taşımaya ve widget'a girmez. 3 günde bir (ayarlanır) "Cevap geldi mi?" bildirimi gelir; iş günü olmayan güne denk gelirse sonraki iş gününe kayar. Cevap gelince görev bugüne alınır. |
| Garanti ve bakım bitişleri | `OrgAsset` üzerinde iki isteğe bağlı tarih. 30 ve 7 gün önce bildirim, aynı kurumda aynı gün bitenler tek bildirimde. Bitiş günü gün ekranındaki şeritte görünür, geçmiş bitişler yalnızca kurum dosyasında kırmızı kalır. |
| Yıl özeti | Kurum, ay, mesai, izin ve masraf dökümü, tek PDF. İçinde bulunulan yılda bugüne kadar sayar. |

Yedek biçimi v4 kaldı; yeni alanlar isteğe bağlı olduğu için eski yedekler okunur.
