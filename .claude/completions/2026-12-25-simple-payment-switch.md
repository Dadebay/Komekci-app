# simple-payment anahtarı (2026-12-25)

- `GET /api/simple-payment` → `{"simple_payment": bool}`. `true`: ödeme alanları gizli, `false`: açık.
- `AppSettingsProvider.paymentsHidden`; açılışta ve uygulama öne gelince okunur. İstek başarısızsa son bilinen değer, hiç yoksa açık.
- Gizlenenler: ana ekran balans çipi, kabinet balans satırı, abunelik kartı/uyarısı, "Töleg" menüsü, hizmet eklerken ödeme ekranı, girişteki ödeme ekranı.
- `true` iken ödenmemiş usta uygulamaya girer; randevu/hizmet kısıtlarını yalnızca sunucu uygular.
- Test: `test/simple_payment_test.dart` (giriş kapısının gizli hali testte yok).
- `release/kamat-1.0.0+3.ipa`: iOS 1.0.0 (3), 2026-12-25 App Store Connect'e yüklendi; simple-payment değişikliğini içerir. Kod o sırada commit edilmemişti.
