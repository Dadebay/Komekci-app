# 2026-12-19 — SMS OTP: app receives the code instead of sending it

Backend now texts a 6-digit code (docs: FLUTTER_OTP.md). App flow:
`POST /v1/auth/otp/request {phone, purpose, role}` → `otp_sent, retry_after`
→ user types code or Android SMS User Consent fills it (existing
`SmsCodeListener`, smart_auth) → `POST /auth/otp/verify {phone, role, code}`.

- `SmsOtpChallenge` is now `{phone, role, retryAfter}`; polling (`/v1/auth/otp/status`) removed.
- `role` defaults to `client` (verify requires it).
- Register then request: a 429 with `retry_after` on `purpose=register` is treated as "code already sent".
- Review accounts still sign in from the request response's tokens.
- Old "send this code to number X" strings removed.

Open: SMS gateway app (SMS_OTP_get_post_method) can send Komekci codes only if the
Komekci backend exposes the jobs/claim/result/heartbeat API; not documented.
