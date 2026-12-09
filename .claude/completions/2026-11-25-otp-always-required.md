# Login/register: SMS kodu hemişe soralýar

**Sene**: 2026-11-25
**Faýllar**: `lib/data/repositories/auth_repository.dart`, `lib/features/auth/application/auth_provider.dart`,
`lib/features/auth/presentation/{login_screen,sms_otp_screen,client_registration_widgets}.dart`,
`test/notification_api_contract_test.dart`

## Problema

Registrasiýa edilen belgi login ekranynda SMS kody soralmazdan içine girýärdi. Enjam logy:

```
POST  /v1/auth/otp/request   127 ms
GET   /me                     53 ms
GET   /connections            299 ms
```

## Sebäbi

Server `POST /v1/auth/otp/request` (we `POST /auth/otp/request`) jogabynda SMS challenge-iň
ýerine `access_token` + `refresh_token` gaýtarýardy. `AuthRepository._storeTokensIfPresent`
jogapda token tapsa olary ýazdyryp `signedIn: true` / `null` challenge gaýtarýardy, çagyryjy
ekranlar bolsa şonda kod ekranyny bütinleý geçip göni home-a geçýärdi. Bu "serweriň test
belgisi" üçin niýetlenendi, emma islendik hasap üçin işleýärdi.

## Çözgüt

Kod soramak üçin edilýän request indi hiç haçan sessiýa döredip bilmeýär:

- `requestOtp` → `Future<int>` (diňe `retry_after`). Jogapda token bolsa `FormatException`.
- `requestSmsOtp` → `Future<SmsOtpChallenge>` (null däl). `verification_id` bolsa challenge
  ulanylýar we token taşlanýar; diňe token gelse `FormatException`.
- `_storeTokensIfPresent` aýryldy; onuň ýerine `_rejectSessionWithoutCode`.
- `login_screen`, `sms_otp_screen` (resend), `client_registration_widgets` (2 ýerde) —
  "kodsuz girildi" şahalary aýryldy.

Indi hemme ýol `verifyOtp` ýa-da `pollSmsOtp` → `verified` üsti bilen geçýär:
müşderi login (SMS iber + poll), usta login (6 belgi), müşderi/usta registrasiýa (6 belgi).

## Barlag

- `flutter analyze lib test` — arassa.
- `flutter test test/notification_api_contract_test.dart` — 7/7 geçdi (3 sany täze test:
  token bilen gelen jogap girişi bermeýär, token saklanmaýar, challenge token-dan ileri tutulýar).
- `flutter test` — `support_chat_screen_test.dart` ýeke özi ýalňyş berýär; `git stash` bilen
  barlanyldy, bu üýtgetmeden öň hem ýalňyş berýär (support ekranyndaky ikona, auth bilen
  baglanyşygy ýok).
- Enjamda synag edilmedi.

## Serwer tarapy (galan iş)

Hakyky düzeltme backend-de: `/v1/auth/otp/request` we `/auth/otp/request` sessiýa token
gaýtarmaly däl. Eger serwer bir belgi üçin *diňe* token gaýtarsa, app indi "Bir zat ýalňyş
gitdi" diýip giriş bermeýär. Beklenýän jogap: `verification_id`, `poll_secret`, `otp`,
`sms_destination`, `expires_in`.
