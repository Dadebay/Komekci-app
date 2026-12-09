# Backend: admin "yazıyor" göstergesi mobil uygulamaya ulaşmıyor

**Durum:** Mobil uygulama (Flutter) hazır, ama admin panelinde mesaj yazılırken müşteri/usta ekranında "Goldaw ýazýar…" çıkmıyor.
**Tarih:** 2026-12-04
**Referans:** `FLUTTER_CHAT.md`, bölüm 6 (Печатает и присутствие) ve bölüm 7 (Сокет)

## Uygulama tarafında doğrulananlar

Uygulama konsolundan alınan log (conversation `2`):

```
connecting wss://komekchi.brandsforlesstm.com/app/1663dafb...?protocol=7&client=flutter&version=1.0&flash=false
event pusher:connection_established
POST /v1/broadcasting/auth                  200
event pusher_internal:subscription_succeeded channel=private-chat.conversation.2
subscribed to private-chat.conversation.2
```

- Soket bağlanıyor, `broadcasting/auth` 200 dönüyor, `private-chat.conversation.2` kanalına abone olunuyor.
- Admin panelinde yazılırken bu kanaldan **hiçbir** `ChatTypingStarted` olayı gelmiyor.
- Uygulama olayı şu koşulda gösterge olarak işliyor: olay adı `ChatTypingStarted` ve `data.sender_type == "admin"`. 5 saniye içinde yeni olay gelmezse göstergeyi kendisi kapatır.

Yani sorun bağlantıda değil, olayın yayınlanmasında.

## Backend'in kontrol etmesi gerekenler

1. **Admin paneli typing isteği atıyor mu?**
   Admin yazarken `POST /api/v1/chat/conversation/{id}/typing` (veya admin'in eşdeğeri) çağrılmalı:
   - yazmaya başlayınca `{ "state": "started" }`
   - yazarken yaklaşık 3 saniyede bir tekrar `started`
   - 1,5 sn sessizlikten sonra veya mesaj gönderilince `{ "state": "stopped" }`

   Admin panel bunu hiç göndermiyorsa sorun frontend/admin tarafında.

2. **Olay doğru kanala yayınlanıyor mu?**
   Müşterinin dinlediği kanal: `private-chat.conversation.{id}`.
   Typing olayı yalnızca `private-chat.admin.inbox` kanalına gidiyor olabilir. Müşteri kanalına da gitmeli.

3. **Olay adı ve gövdesi doğru mu?**
   Olay adı `ChatTypingStarted` ve `ChatTypingStopped` olmalı. Başında nokta (`.`) olmamalı. Namespace'li (`App\Events\ChatTypingStarted`) de olur, uygulama son parçayı alıyor.

   Gövde:

   ```json
   {
     "conversation_id": 2,
     "sender_type": "admin",
     "sender_id": 1
   }
   ```

   `sender_type` mutlaka `"admin"` olmalı. `null`, `"support"` veya başka değer gelirse uygulama yok sayar.

4. **Olay kuyruğa mı gidiyor?**
   `ShouldBroadcast` kullanıyorsa queue worker çalışıyor mu? Typing gibi anlık olaylar için `ShouldBroadcastNow` daha güvenli. Queue gecikirse gösterge hiç görünmez veya yazma bittikten sonra çıkar.

5. **Hız sınırı:** Dokümanda 60 typing sinyali/dakika yazıyor. 3 saniyede bir tekrar etmek tam 20/dk eder, sorun olmaz. Admin tarafı bu limite takılıp sessizce 429 alıyor olabilir mi, loglara bakın.

## Hızlı test (backend)

Conversation 2 için admin olarak yazın ve Reverb tarafında şunu doğrulayın:

```bash
php artisan reverb:start --debug
```

Debug çıktısında `private-chat.conversation.2` kanalına giden `ChatTypingStarted` mesajı görünmeli. Görünmüyorsa olay hiç yayınlanmıyor. Görünüyorsa ama uygulama almıyorsa bana haber verin, uygulama tarafını tekrar inceleriz.

## Aynı sorun başka olaylarda da var mı?

Admin bir mesaj gönderdiğinde uygulama `ChatMessageCreated` olayı alıyor mu? Alıyorsa sadece typing eksik. Almıyorsa (mesajlar yalnızca yoklama ile geliyorsa) tüm yayın zinciri eksik demektir, kanal/olay adı genel olarak kontrol edilmeli.

## Mobil tarafta doğrulama

Uygulamayı debug modunda çalıştırıp konsolda `[chat-ws]` satırlarına bakın. Admin yazarken şu satır görünmeli:

```
[chat-ws] event ChatTypingStarted channel=private-chat.conversation.2
```

Bu satır görünüyorsa uygulama göstergeyi çıkarır.
