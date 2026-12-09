# Birleşik SMS doğrulaması

Kaynak: backend geliştiricisinin `FLUTTER_OTP (2).md` belgesi.
Bu sözleşme, önceki `2026-11-25-otp-always-required.md` notundaki gelen SMS
kodunu girme akışının yerini alır.

- Müşteri ve usta kaydı: `/auth/register` ile pending hesap oluşturulur,
  ardından `/v1/auth/otp/request` isteği `purpose: register` ve ilgili rolle
  gönderilir. Kayıt isteği SMS göndermez ve oturum oluşturmaz.
- Müşteri ve usta girişi: aynı `/v1/auth/otp/request` isteği `purpose: login`
  ve seçilen rolle gönderilir. Mevcut hesaba giriş kısayollarında rol bilinmediği
  için alan gönderilmez; sunucu hesabın rolünü korur.
- Kullanıcı, sunucudan gelen kodu `sms_destination` numarasına SMS ile gönderir.
  Tüm yollar `SmsOtpScreen` kullanır; eski kod giriş ekranı ve
  `/auth/otp/verify` üzerinden oturum oluşturma yolu kaldırılmıştır.
- Sorgulama aralığı yanıttaki `poll_seconds`, geçerlilik süresi `expires_in`
  alanından alınır. Doğrulama `failed`, `expired` veya yanlış sır nedeniyle
  `404` döndürürse sorgulama durur. `failed` yanıtındaki sunucu mesajı gösterilir.
- Yeni kod isteği için 60 saniye beklenir; `429` yanıtındaki
  `details.retry_after` değeri de uygulanır.
- Oturum yalnız `/v1/auth/otp/status` yanıtında `status: verified` ve geçerli
  token çifti olduğunda oluşturulur. `/me` bunun ardından çağrılır.
- Usta kayıt sonrası hizmet hatırlatıcısı ve abonelik yönlendirmesi korunur.

Doğrulama: `flutter analyze lib test` temiz. OTP sözleşmesi, ekran akışları,
usta giriş kapısı ve hizmet hatırlatıcısı için ilgili 24 test geçti.
Canlı SMS gönderimi ve yeni sürümün fiziksel cihaza kurulumu yapılmadı.
