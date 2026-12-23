# Splash videosu ve sunucu kontrolü

- `assets/videos/splash_intro.mp4` splash'te bir kez oynar; açılamazsa uygulama yine devam eder.
- Ping = `GET /settings/public` (`AppSettingsProvider.loaded`). Cevap gelene kadar splash kalır, 3 sn arayla tekrar dener.
- İstisna: kayıtlı `/me` verisi olan usta çevrimdışı modda girer.
- Android açılış ikonu bilerek boş; zemin tam beyaz (video da beyaz zemine yeniden kodlandı, alt sistem çubuğu splash'te beyaz). Eski KÖMEKÇI logoları silindi.
- Doğrulama: analiz temiz, testler geçti, Samsung A34'te (debug) sunucu açıkken denendi. Sunucu kapalı hali yalnızca widget testiyle; iOS simülatörde (iPad) açılış, dil, rol ve giriş ekranları görüldü. Shorebird 2026-12-23 kaldırıldı.

## Kömekçi → Kamat

- Görünen ad (Android/iOS etiketi, giriş, rol, profil, hatırlatıcı metni, push yedek başlığı) ve bildirim logosu değişti.
- Bilerek aynı kalan: `komekci` paket adı, saklama anahtarları, bildirim kanalı/konu adları, Firebase projesi, API adresi.
