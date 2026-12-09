# Ozan

Kaan'ın gece dinlemek için kişisel uyku hikayeleri uygulaması (iPhone, iOS 17+).

- **Hikayeler:** `Stories/*.md`. Üstte kısa bir bilgi bloğu (`id`, `title`, `genre`, `mood`, `source`), altında metin. Boş satır paragraf, `---` bölüm geçişi (seslendirmede uzun duraklama) demek.
- **Seslendirme:** `scripts/narrate.py` (Azure veya ElevenLabs). Codemagic'te `ozan_tts` ortam değişkeni grubu tanımlıysa derleme sırasında yalnızca yeni ya da değişen hikayeler seslendirilir. Ses yoksa uygulama iPhone'un Türkçe sesini kullanır.
- **Uygulama:** `App/` (SwiftUI). Proje `project.yml`'den XcodeGen ile üretilir.
- **Derleme:** Codemagic `ozan-adhoc` iş akışı → `Ozan.ipa`.
- **Kurulum:** IPA'yı ve `tools/Ozan-Kur.bat`'ı İndirilenler'e koy, iPhone USB'de takılıyken bat dosyasını çalıştır.

Özellikler: uyku zamanlayıcısı (sonda yavaşça kısılır), yağmur/dalga/şömine/uğultu arka plan sesleri, kilit ekranı kontrolleri, kaldığın yerden devam, ekranı karartma, metni okuma.
