# Telegram yazılım işi botu

Bu bot, [Aýterek işveren ilanlarını](https://ayterek.com/tk/category/Is-orunlar-(isgar-gozleyanler)-2366) ve [Business Turkmenistan iş ilanlarını](https://business.com.tm/tm/work/ish/is-orunlary) tarar. Web, mobil uygulama, React, Flutter, frontend, backend ve benzeri yazılım geliştirme ilanlarını Telegram'da kısa özet ve ilan bağlantısıyla gönderir. Aýterek'in iş arayanlar kategorisini okumaz.

## Kurulum

Python 3.10+ gerekir. Komutları depo kök klasöründen çalıştırın:

```sh
python3 -m venv job_alert_bot/.venv
job_alert_bot/.venv/bin/pip install -r job_alert_bot/requirements.txt
cp job_alert_bot/.env.example job_alert_bot/.env
```

Telegram'da [@BotFather](https://t.me/BotFather) ile `/newbot` komutunu kullanıp bir bot oluşturun. Verdiği token'ı `job_alert_bot/.env` içindeki `TELEGRAM_BOT_TOKEN` değerine yazın. Token'ı Git'e eklemeyin veya başkalarıyla paylaşmayın.

Önce kaynak taramasını kontrol edin:

```sh
job_alert_bot/.venv/bin/python -m job_alert_bot --check
```

Sonra botu başlatın:

```sh
job_alert_bot/.venv/bin/python -m job_alert_bot
```

macOS'ta `job_alert_bot/start.command` dosyasını Terminal'den çalıştırarak da başlatabilirsiniz. Bot açık kaldığı sürece Terminal penceresini kapatmayın.

Telegram'da kendi botunuza `/start` gönderin. İlk açılışta bulunan son beş eşleşen ilan gelir; daha sonra yeni ilanlar otomatik gelir. `/latest` son beş ilanı gösterir, `/pause` bildirimleri durdurur, `/resume` açar, `/status` kaynakların son başarılı tarama zamanlarını gösterir. Terminal veya sunucu açık kaldığı sürece bot çalışır. Kalıcı kullanım için bir VPS'te `systemd` servisi olarak çalıştırabilirsiniz.

## Bu Mac'teki otomatik servis ve paylaşım

Bot bu Mac'te `~/Library/LaunchAgents/local.dadebay.yaka.developer-jobs-bot.plist` ile oturum açıldığında otomatik başlar ve kapansa yeniden açılır. Servis çalışırken `start.command` dosyasını ayrıca çalıştırmayın; iki süreç aynı Telegram güncellemelerini almaya çalışır. Durumu ve günlüğü kontrol etmek için:

```sh
launchctl list | grep local.dadebay.yaka.developer-jobs-bot
tail -n 30 ~/Library/Logs/developer-jobs-bot-error.log
```

Bot bağlantısı: [t.me/searching_job_job_bot](https://t.me/searching_job_job_bot). Bunu arkadaşlarınızla paylaşın. Her kişi botu kendi özel sohbetinde açıp `/start` gönderirse kendi bildirimlerini alır; `/pause` sadece o kişinin bildirimlerini durdurur. Botun çalışması için **bu Mac'in açık, uyanık, internete bağlı ve kullanıcı oturumunun açık** olması gerekir. Mac kapalıyken veya uykudayken de 7/24 hizmet için botu sürekli açık bir sunucuya taşımak gerekir.

## Bağlantı ve ayarlar

`SOURCE_FETCH_MODE=direct` varsayılandır. Botun çalıştığı makinenin iki siteye ve `api.telegram.org` adresine erişebilmesi gerekir. Türkiye/Türkmenistan'daki VPN'siz bağlantınızda siteler açılıyorsa tarama doğrudan oradan yapılır. Bu geliştirme ortamında sitelere doğrudan HTTPS bağlantısı kapanıyor; bu yüzden doğrulama için `SOURCE_FETCH_MODE=translate` kullanılabilir. Bu mod, **yalnızca herkese açık ilan sayfalarını** Google Translate geçidi üzerinden okur; Telegram token'ı oraya gönderilmez. Geçit her zaman çalışmayabileceği için normal kullanımda `direct` önerilir.

`CHECK_INTERVAL_MINUTES` varsayılan olarak 30'dur (en az 5). İlk taramada Aýterek'in 12, Business Turkmenistan'ın 20 sayfası; sonraki taramalarda sırasıyla 3 ve 2 sayfa okunur. Daha eski bir ilan sonradan düzenlenirse veya yeni ilanlar tek aralıkta bu sayfaların dışına taşarsa bot onu kaçırabilir. Veriler `DATABASE_PATH` içindeki SQLite dosyasında saklanır. `/status` ile bir kaynağın bağlantı hatasını son başarılı tarama zamanından anlayabilirsiniz; ayrıntılar terminal günlüğünde görünür.

Bot, ilanları yalnızca kaynaklarından okur. Başvuru yapmaz ve ilan yayımlamaz.
