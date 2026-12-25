# Play Store ekran görüntüleri (2026-12-24)

- `release/play_store/`: 8 adet 1080x1920 PNG (Rusça), `ekran_goruntuleri/` ham ekranlar, `CHATGPT_PROMPT.md`.
- Ekranlar gerçek arayüzden, demo verili geçici bir derlemeyle telefonda alındı; telefona önceki APK geri yüklendi.
- Uygulama kodu değişmedi.
- `release/play_store/pixel/`: aynı 8 ekranın Pixel 8 emülatör çerçeveli ikinci tasarımı.
- `release/app_store/iphone_18_pro_max/`: iPhone 18 Pro Max simülatöründen 8 görsel, 1320x2868.
- `release/kamat-1.0.0+1.aab`: `flutter build appbundle --release --build-name=1.0.0 --build-number=1`; pubspec.yaml 1.0.3+4 olarak kaldı.
- `release/kamat-1.0.0+2.ipa`: iOS 1.0.0; build 1 App Store Connect'te zaten kullanılmış, yükleme reddedildi (2026-12-25). Build 2 2026-12-25 tarihinde yüklendi (işleniyor).
- `release/app_store/iphone_6_3_inch/`: aynı 8 görsel 1206x2622 (App Store Connect 6.1"/6.3" alanı).
