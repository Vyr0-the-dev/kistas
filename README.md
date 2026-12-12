<div align="center">

<img src="assets/images/app_icon.png" alt="Kıstas" width="96">

# Kıstas

**Android ve Windows masaüstü için yerel öncelikli, sıfır bulut sınav takip ve çalışma masası.**

[![Son Sürüm](https://img.shields.io/badge/Releases-Android%20%2B%20Windows-0E6251?style=flat-square)][releases]
[![Flutter](https://img.shields.io/badge/Flutter-3.44%2B-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.10%2B-0175C2?style=flat-square&logo=dart&logoColor=white)](https://dart.dev)
[![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20Windows-1A1916?style=flat-square)][releases]
[![Lisans: MIT](https://img.shields.io/badge/Lisans-MIT-5D5952?style=flat-square)][license]

[İndir (Releases)][releases] · [Özellikler](#ozellikler) · [Ekran Görüntüleri](#ekran-goruntuleri) · [PC ↔ Telefon Senkron](#pc--telefon-yerel-senkronizasyon) · [Geliştirme](#gelistirme)

</div>

---

**Kıstas**, KPSS, TYT, AYT, YDS veya kendi belirlediğin ders müfredatın için soru çözüm kayıtlarını, deneme net seyrini, haftalık çalışma programını ve fotoğraflı hata defterini tek bir kod tabanıyla hem **Android** hem **Windows PC** üzerinde yönetmeni sağlar.

Tüm veriler ve soru fotoğrafları cihazında tutulur; bulut hesabı, abonelik veya üçüncü parti sunucu gerektirmez. Aynı ev Wi-Fi ağında **QR kod okutarak** telefonunla bilgisayarın arasında uçtan uca `HMAC-SHA256` imzalı iki yönlü eşitleme yapabilirsin.

## İndir

Her iki platformun güncel sürümü doğrudan [GitHub Releases][releases] sayfasında yayınlanır:

| Platform | Paket | Kurulum |
|---|---|---|
| **Android** | `kistas-release.apk` | [Son sürümden indir][releases] ve APK dosyasını aç |
| **Windows (x64)** | `kistas-windows-x64.zip` | [Son sürümden indir][releases], arşivi bir klasöre çıkar ve `kistas.exe` dosyasını çalıştır |

<a id="ozellikler"></a>
## Özellikler

| Alan | Neler Sunar |
|---|---|
| **Atölye Kâğıdı Tasarım Dili** | Açık (`Atölye Kâğıdı`) ve Koyu (`Atölye Gece`) odaklı editoryal arayüz; `Newsreader` + `JetBrains Mono` tipografi, masaüstünde sol navigasyon rayı ve geniş ekran dostu çok sütunlu yerleşim. |
| **Soru, Deneme & Müfredat** | Hazır sınav paketleri (TYT, AYT, KPSS, YDS) ve özel ders/konu oluşturucu; 4 yanlış 1 doğru, 3 yanlış 1 doğru veya cezasız net hesap kuralları; trend ve zayıf konu analizleri. |
| **Yıldızlı Hata Defteri & PDF Kitapçık** | Soru fotoğraflarını içerik-adresli (`SHA-256`) kasada sakla; Windows'ta `Win+Shift+S` sonrası `Ctrl+V` ile doğrudan panodan soru yapıştır; seçili yanlışlardan basılabilir **A4 PDF kitapçık** üret. |
| **PC ↔ Telefon Yerel Wi-Fi Senkron** | Bulut, kablo ve ADB olmadan aynı Wi-Fi'da **QR kod** veya **6 haneli PIN** ile tek seferlik eşleştirme; `HMAC-SHA256` imzalı iki yönlü delta (LWW + silme tombstone) ve eksik fotoğraf aktarımı. |
| **Reklamsız Uygulama İçi Video** | Haftalık programa veya odak atmosferine eklenen YouTube/Vimeo/ders linkleri harici tarayıcıya atmadan uygulama içinde reklamsız açılır (`0.75x–2x` hız, `±10 sn`, masaüstünde yan ders notu paneli, telefonda yatay tam ekran). |
| **Haftalık Program & Odak** | Sürükle-bırak haftalık çalışma takvimi, haftaya özel tekrar kuralları, Pomodoro/kronometre ve günlük/haftalık bildirim hatırlatıcıları. |
| **Gemini AI Asistanı** | Doğal dille hızlı soru kaydı, fotoğraf üzerinden soru çözümü yardımı ve zayıf konu koçluğu (kendi ücretsiz API anahtarınla, yalnızca cihazdan doğrudan çağrı). |
| **Tam `.kistas` Yedekleme** | Tüm veritabanı kayıtlarını ve soru fotoğraflarını tek bir `.kistas` ZIP arşivinde dışa aktar veya geri yükle (eski JSON yedekleriyle geriye uyumlu). |

<a id="ekran-goruntuleri"></a>
## Ekran Görüntüleri

### Windows Masaüstü (`Atölye Kâğıdı` & `Atölye Gece`)

| Çalışma Masası (Açık) | PC ↔ Telefon QR Senkron (Koyu) |
|:---:|:---:|
| <img src="screenshots/desktop_home_light.png" alt="Windows Çalışma Masası"> | <img src="screenshots/desktop_sync_dark.png" alt="Windows QR Senkron"> |

### Android Mobil

<div align="center">

| Çalışma Masası (Açık) | Reklamsız Ders Videosu (Koyu) |
|:---:|:---:|
| <img src="screenshots/mobile_home_light.png" alt="Mobil Ana Ekran" width="260"> | <img src="screenshots/mobile_video_dark.png" alt="Mobil Reklamsız Video Oynatıcı" width="260"> |

</div>

<a id="pc--telefon-yerel-senkronizasyon"></a>
## PC ↔ Telefon Yerel Senkronizasyon

1. Bilgisayarın ve telefonun aynı ev Wi-Fi ağına bağlı olsun (USB kablo veya ADB gerekmez).
2. Bilgisayarda sol ray altındaki **PC ↔ Telefon Senkron** kartını aç — ekranda `kistas://pair` QR kodu ve 6 haneli PIN oluşur.
3. Telefonda **Profil → PC ↔ Telefon Senkron → Kamera ile QR Tara** (veya telefonun kendi kamerası) ile QR kodu okut.
4. İki cihaz 256-bit ortak anahtar oluşturur; sonraki tüm eşitlemelerde yalnızca değişen kayıtlar ve eksik fotoğraflar `HMAC-SHA256` doğrulamasıyla yerel ağda aktarılır.

## Mimari & Teknolojiler

| Katman | Kullanılan Teknoloji |
|---|---|
| **Çatı & Arayüz** | Flutter 3.44+ (tek kod tabanı: Android + Windows), `Newsreader` & `JetBrains Mono`, yerel Win32 GDI+ şeffaf açılış animasyonu |
| **Yerel Depolama** | [Isar](https://isar.dev), `shared_preferences`, içerik-adresli `kistas_media/` (`SHA-256`), `.kistas` ZIP arşivi (`archive`) |
| **Yerel P2P Senkron** | `dart:io` HTTP sunucu + UDP keşif, `crypto` (`HMAC-SHA256`), `qr` vektör QR üretici, Android Google Code Scanner |
| **Video & Belgeler** | `flutter_inappwebview` (Windows Edge WebView2 + Android WebView), `pdf` (A4 kitapçık), `file_picker`, `image_picker` |
| **Yapay Zeka** | Gemini API (kullanıcının kendi anahtarı, cihaz içi saklama) |

<a id="gelistirme"></a>
## Geliştirme

**Gereksinimler:** [Flutter SDK](https://docs.flutter.dev/get-started/install) 3.44+ (Dart 3.10+), Windows derlemesi için Visual Studio C++ araç takımı ve NuGet CLI.

```bash
# 1. Bağımlılıkları kur
flutter pub get

# 2. Statik analiz ve testleri çalıştır
flutter analyze --no-fatal-infos
flutter test

# 3. Android Release APK üret
flutter build apk --release

# 4. Windows Release (.exe) üret
flutter build windows --release
```

> **Gemini AI:** Yapay zeka özellikleri isteğe bağlıdır. [Google AI Studio](https://aistudio.google.com/apikey) üzerinden ücretsiz anahtar alıp **Ayarlar → AI Asistanı** bölümünden girebilirsin; anahtar yalnızca cihazında saklanır.

<details>
<summary>Proje dizin yapısı</summary>

```text
lib/
├── core/
│   ├── data/          # Isar veritabanı, entity tanımları, hazır müfredat paketleri
│   ├── models/        # Soru, deneme, program bloğu, sınav profili modelleri
│   ├── repositories/  # Durum yönetimi, LWW merge ve .kistas arşiv yedekleme
│   ├── services/      # Medya deposu, pano/dosya seçici, QR tarayıcı, video ayrıştırıcı, Gemini
│   ├── sync/          # SyncMetadataStore (tombstone) ve LanSyncService (HTTP/UDP/HMAC)
│   ├── theme/         # Atölye Kâğıdı & Atölye Gece renk ve tipografi sistemi
│   └── widgets/       # DesktopPageFrame, GlassPanel, ortak bileşenler
└── features/
    ├── dashboard/     # Masaüstü ray + mobil kabuk, Çalışma Masası, seri takibi
    ├── questions/     # Kayıt sihirbazı, hızlı ekle, konu özetleri, odak zamanlayıcı
    ├── analysis/      # Deneme/soru trend grafikleri, kayıtlar ve AI koç
    ├── mistakes/      # Hata Defteri, Yıldızlı Kasa, A4 PDF kitapçık üretici
    ├── schedule/      # Haftalık sürükle-bırak çalışma programı
    ├── sync/          # PC ↔ Telefon QR/PIN senkron ekranı
    ├── video/         # Reklamsız uygulama içi video oynatıcı (PC + Android)
    ├── curriculum/    # Müfredat ve sınav paketi merkezi
    └── settings/      # İki sütunlu masaüstü / mobil Profil ve Ayarlar
```

</details>

---

<div align="center">

**[MIT Lisansı](LICENSE)** — © 2026 Vyr0

</div>

[releases]: https://github.com/Vyr0-the-dev/kistas/releases/latest
[license]: LICENSE
