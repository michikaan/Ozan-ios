# Ozan

Kaan'ın gece dinlemek için kişisel uyku hikayeleri uygulaması (iPhone, iOS 17+).

- **Hikayeler:** `Stories/*.md`. Üstte kısa bir bilgi bloğu (`id`, `title`, `genre`, `mood`, `source`), altında metin. Boş satır paragraf, `---` bölüm geçişi (seslendirmede uzun duraklama) demek.
- **Çevrimiçi katalog:** `Stories/` klasörüne her yeni hikaye eklendiğinde GitHub Actions (`.github/workflows/library.yml`) onu seslendirir ve `pages` dalına koyar; GitHub Pages bunu `https://michikaan.github.io/Ozan-ios/library.json` adresinde yayınlar. Uygulama her açılışta kataloğu yeniler ve sesleri arka planda indirir. **Yeni hikaye için uygulamayı yeniden derlemek gerekmez.**
- **Seslendirme:** `scripts/narrate.py` (Azure veya ElevenLabs). Anahtarlar GitHub → Settings → Secrets and variables → Actions altında: `AZURE_SPEECH_KEY` + `AZURE_SPEECH_REGION`, ya da `ELEVENLABS_API_KEY`. Ses yoksa uygulama iPhone'un Türkçe sesini kullanır.
- **Uygulama:** `App/` (SwiftUI). Proje `project.yml`'den XcodeGen ile üretilir.
- **Derleme:** Codemagic `ozan-adhoc` iş akışı → `Ozan.ipa`.
- **Kurulum:** IPA'yı ve `tools/Ozan-Kur.bat`'ı İndirilenler'e koy, iPhone USB'de takılıyken bat dosyasını çalıştır.

Özellikler: uyku zamanlayıcısı (sonda yavaşça kısılır), yağmur/dalga/şömine/uğultu arka plan sesleri, kilit ekranı kontrolleri, kaldığın yerden devam, ekranı karartma, metni okuma.
