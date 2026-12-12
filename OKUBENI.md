# PoloPlay

iPhone'da çalışan, Tesla arayüzüne benzer bir araç ekranı. Telefon araç tutucuda yatay durur ve
ses arabanın radyosuna AUX kablosuyla gider. Mikrofon olarak her zaman iPhone'un kendi mikrofonu
kullanılır.

## Ekran düzeni
- **Sol panel:** Hız (GPS, km/h), beyaz sunroof'lu Polo 2014 üstten görünümü ve müzik kartı.
  Araç hızlandıkça Polo'nun altındaki yol şeritleri akar. Polo'ya dokununca araç paneli açılır.
- **Sağ:** Tam ekran harita. Trafik yoğunluğu ve 3B görünüm açık, uydu görünümüne geçilebilir.
- **Alt çubuk:** Polo, Telefon, Müzik, 🎤 sesli komut, Mesajlar, Navigasyon, Ayarlar ve ses seviyesi
  (‹ › düğmeleri, ortaya dokununca sessiz).
- Uygulamalar Tesla'daki gibi haritanın üzerine açılır. Kapatmak için ✕'e dokun ya da başlığı aşağı kaydır.

## Özellikler
| Bölüm | Neler yapılabilir |
|---|---|
| Navigasyon | Adres veya yer arama, rota çizme, dönüş kartı ("350 m · Sağa dönün"), varış saati, kalan süre ve mesafe. Türkçe sesli yönlendirme konuşurken müziği kısar. Rotadan çıkınca rota yeniden hesaplanır. Ev ve İş kısayolları var. Araç ilerledikçe harita yönü döner ve görünüm eğilir. |
| Müzik | Kaynak seçilebilir: **Apple Music** (tam kontrol, kitaplık), **Spotify** (çalan şarkı, kapak, listelerim, arama; kontrol Premium ister, yoksa Kısayollar), **YouTube Music / diğer** (oynat/duraklat, ileri/geri Kısayollar ile; "X çal" YouTube Music'te arar). |
| Telefon | Favoriler, kişiler, uygulamadan yapılan son aramalar ve tuş takımı. Arama sesi AUX'tan, mikrofon iPhone'dan gelir. |
| Mesajlar | Kişi seçip hazır yanıtı ya da sesle yazdığın metni gönderirsin. Navigasyon açıksa varış saatini içeren hazır mesaj da çıkar. |
| Sesli komut | "Annemi ara", "Kadıköy'e git", "Eve git", "Tarkan çal", "Sonraki şarkı", "Ahmet'e mesaj at yoldayım", "Sesi aç", "Ne kadar kaldı", "Rotayı iptal et", "Arabam nerede", "Saat kaç" |
| Polo paneli | Yolculuk bilgisayarı (mesafe, sürüş süresi, ortalama ve en yüksek hız; sıfırlanabilir). Park yerini kaydeder ve yürüyerek arabaya götürür. |
| Ayarlar | Tema (otomatik, koyu, açık), uydu, trafik, sesli yönlendirme, Ev ve İş adresi, ses çıkışı kontrolü ve ses testi, ekranı açık tutma. |

## AUX ve mikrofon
- iPhone'a **Lightning–3,5 mm** (ya da USB-C–3,5 mm) adaptör takılır, oradan AUX kablosu radyoya gider.
- Ayarlar > Ses > Çıkış satırında "AUX / Kulaklık çıkışı ✓" yazıyorsa bağlantı doğru. "Çal"
  düğmesiyle ses testi yapabilirsin.
- 4 pinli bir AUX kablosu iPhone'a "mikrofonlu kulaklık" gibi görünebilir. PoloPlay bu durumda da
  sesli komutlarda iPhone'un kendi mikrofonunu zorla seçer.
- Ekran sürüş boyunca açık kalır. Uygulama arka plana geçse de navigasyon ve sesli yönlendirme sürer.

## Bilmen gerekenler (iOS sınırları)
- iOS, hiçbir uygulamanın gelen SMS ve iMessage'ları okumasına izin vermez. Mesaj **gönderme** tam çalışır.
- iOS başka uygulamaların çalan şarkısını paylaşmaz. Spotify için bu bilgi Spotify'ın kendi API'sinden
  alınır. YouTube Music'in böyle bir API'si yok; orada kontrol çalışır ama şarkı adı görünmez.

## Müzik kaynakları kurulumu
**Spotify (isteğe bağlı, şarkı adı ve kapak için):**
1. developer.spotify.com → Dashboard → Create app.
2. Redirect URI: `poloplay://spotify-callback`, API olarak **Web API** seç, kaydet.
3. Client ID'yi kopyala → PoloPlay > Müzik > Spotify > Client ID → "Spotify ile giriş yap".

**YouTube Music ve diğer tüm uygulamalar (Spotify Premium yoksa Spotify da):**
Kısayollar uygulamasında, her birine tek eylem koyarak 3 kısayol oluştur:
| Kısayol adı | Eylem |
|---|---|
| `PP Oynat` | Oynat/Duraklat |
| `PP Sonraki` | İleri Atla |
| `PP Onceki` | Geri Atla |
Düğmeye basınca Kısayollar bir an açılıp PoloPlay'e geri döner.
- Bir numarayı aramadan önce iOS her seferinde "Ara" onayı ister. Bu Apple'ın kuralı, kaldırılamaz.
- Sesli komut internet bağlantısıyla en iyi sonucu verir.

## Kurulum (PusulAI ile aynı yol)
1. Bu klasörü GitHub'da bir depoya yükle (ör. `poloplay`). `github-workflow/ios-ipa.yml` dosyası depoda
   `.github/workflows/ios-ipa.yml` yoluna konmalı (Windows bu klasöre doğrudan yazdırmadı).
2. **Actions** sekmesinde "PoloPlay iOS (.ipa)" iş akışı kendiliğinden çalışır. Elle başlatmak için
   **Run workflow** düğmesini kullan. Yaklaşık 5–8 dakika sürer.
3. **Releases** bölümünde `PoloPlay.ipa` dosyası çıkar. Onu indir.
4. **Sideloadly** ile iPhone'a kur. Ücretsiz Apple ID ile kurulan uygulama 7 gün sonra yeniden
   yüklenmeli.
5. İlk açılışta konum, Apple Music ve Kişiler izinlerini ver. Mikrofon ve konuşma tanıma izni ilk
   sesli komutta istenir.

> Not: Depo özel (private) olursa GitHub'ın macOS derleme dakikaları ücretsiz kotadan 10 kat hızlı
> düşer (aylık yaklaşık 200 dakika, bu da 25–40 derleme eder). Herkese açık depoda süre sınırı yoktur.

## Proje yapısı
```
project.yml                  XcodeGen proje tanımı (iOS 17+, yalnızca yatay)
.github/workflows/ios-ipa.yml  imzasız .ipa derlemesi
PoloPlay/
  PoloPlayApp.swift          giriş noktası
  Core/                      AppModel (merkez), VoiceCommand (Türkçe komutlar), TR (biçimlendirme), Theme
  Services/                  Konum, Navigasyon, Müzik, Kişiler, Ses yönlendirme (AUX/mikrofon), Ses seviyesi, Sesli asistan, Hava
  Views/                     Ana ekran, sol panel, harita, dock, arama, sesli asistan
  Views/Panels/              Polo, Telefon, Müzik, Mesajlar, Ayarlar
  Assets.xcassets            Polo görseli, uygulama ikonu
```
