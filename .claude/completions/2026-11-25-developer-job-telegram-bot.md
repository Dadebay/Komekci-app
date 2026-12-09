# Telegram yazılım işi botu

- `job_alert_bot/` altında bağımsız Python botu eklendi.
- Aýterek'in işveren ilanları JSON uç noktası ve Business Turkmenistan'ın HTML ilan listesi taranıyor.
- Yazılım geliştirme ilanları filtreleniyor; Telegram özel sohbetine kısa özet ve doğrudan ilan bağlantısı gönderiliyor.
- SQLite ile sohbet aboneliği ve gönderilen ilanlar saklanıyor.
- Kurulum ve bağlantı modu `job_alert_bot/README.md` içinde.
- Doğrulama: `python -m unittest job_alert_bot.test_bot -v` ve `SOURCE_FETCH_MODE=translate python -m job_alert_bot --check`.

25.11.2026 devamı: Kullanıcının yerel BotFather token'ı doğrulandı. `@searching_job_job_bot` için komut menüsü ve açıklama ayarlandı. macOS LaunchAgent kuruldu; servis oturum açıldığında başlıyor. Telegram Desktop üzerinden `/start` gönderildi ve botun karşılama mesajıyla beş ilanı ilettiği gözlendi. SQLite'ta bir aktif abone ve beş gönderim doğrulandı. Token `.env` içinde kalıyor; dosya izni `600`.
