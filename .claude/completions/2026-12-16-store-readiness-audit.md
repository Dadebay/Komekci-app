# Store readiness audit — 2026-12-16

Read-only audit of 1.0.2+3 (uncommitted working tree). No app code changed.

## Blockers
- iOS release build fails: `komekci_alert.caf` reference in `ios/Runner.xcodeproj/project.pbxproj:67` needs `path = Runner/komekci_alert.caf`. Verified in a temporary copy: the unsigned build then passes.
- Master subscription is paid in-app by bank card WebView / SMS balance transfer, not Apple IAP or Play Billing.
- `open_filex` adds READ_MEDIA_IMAGES/VIDEO/AUDIO to the release bundle (Play photo/video policy).
- No privacy policy or terms link in the app.
- A master held at the payment gate (`MasterEntryGate`) cannot reach account deletion.
- `PermissionReminderHost` re-prompts every 30 s, with "Later" before the system prompt.
- Review accounts: the 2026-11-28 check got an SMS challenge, contrary to `docs/RELEASE.md`. Not rechecked.

## Verified
- `flutter analyze`: clean. Signed AAB builds; upload certificate matches `docs/RELEASE.md`; target SDK 36; arm64 libraries 16 KB aligned.
- `flutter test`: 137 passed, 16 failed. The two test files do not provide `AuthProvider`, which `home_shells.dart` now reads; the app provides it.

## Not verified
- API reachability: TLS was dropped from this Mac, which was on a VPN. Certificate expires 2026-12-30 per `docs/backend-ssl-chain-issue.md`.
- Signed iOS archive, real-device run, store consoles.

## Fixed the same day (uncommitted)
- iOS: sound-file path; permission texts in en/ru/tk (`ios/Runner/*.lproj/InfoPlist.strings`).
- Android: READ_MEDIA_IMAGES/VIDEO/AUDIO removed from the merged manifest.
- Account deletion added to the payment gate.
- Permission reminder: once per launch, only for refused permissions. Calendar is first asked when a booking is saved.
- Test setups now provide `AuthProvider` and `SupportUnreadProvider`.
- Result: analyze clean, 154 tests pass, signed AAB and unsigned iOS release build.

Still open: in-app subscription payment, privacy policy/terms links, review accounts, server access and certificate, device testing.
