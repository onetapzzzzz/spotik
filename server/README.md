# Spotik server

go-librespot (в России, на VPS) → raw PCM через fifo → gateway → WebSocket на iPhone.
Телефон ходит только на этот сервер, Spotify видит только IP VPS.

```
iPhone ──wss──> Caddy(TLS) ──> gateway ──http/ws──> go-librespot ──> Spotify
                                  ▲  PCM s16le 44.1k stereo ──fifo──┘
```

## Запуск

На каждого пользователя свой go-librespot (свой аккаунт Spotify), свой токен и своя fifo. Шлюз определяет пользователя по токену.

```bash
cp .env.example .env           # DOMAIN и PUBLIC_IP
cp users.example.json users.json   # токены: openssl rand -hex 32 для каждого
docker compose up -d --build
```

На этом VPS порты 80/443 заняты, поэтому Caddy слушает `:8443` с собственным CA (`tls internal`).
Приложение должно пиннить корневой сертификат: `docker exec spotik-caddy-1 cat /data/caddy/pki/authorities/local/root.crt`.

## Первый вход в Spotify (один раз на пользователя)

1. Туннель: `ssh -L 36842:localhost:36842 user@VPS` (для жены порт 36843).
2. Ссылка в логах: `docker compose logs librespot-me | grep authorize` (или `librespot-wife`).
3. Открой её в браузере, войди в **свой** аккаунт Spotify и подтверди. Креды сохранятся в volume.

Новый пользователь: добавь запись в `users.json`, `librespot/<name>.yml` (свои `device_name`, pipe и `callback_port`) и сервис в compose.

## API (все запросы с `Authorization: Bearer <API_TOKEN>`)

| | |
|---|---|
| `GET /health` | статус, число слушателей (без токена) |
| `WS /audio?token=…` | первое сообщение JSON `{format,rate,channels}`, дальше бинарные чанки PCM s16le по 20 мс |
| `WS /events?token=…` | события плеера из go-librespot (смена трека, пауза, seek) |
| `/api/status`, `/api/player/play` (POST `{"uri":"spotify:track:…"}`), `/api/player/pause`, `/resume`, `/next`, `/prev`, `/seek`, `/volume` | проксируются в go-librespot |
| `/api/web-api/v1/…` | проксируется в Spotify Web API (поиск, библиотека, плейлисты) от имени вашего аккаунта |

Проверка: `curl -H "Authorization: Bearer $API_TOKEN" https://$DOMAIN/api/status`

## Заметки

- **Качество**: 320 kbps Vorbis от Spotify, на телефон идёт без пережатия (PCM ≈ 1.4 Мбит/с). Если мобильный канал слабый, позже добавим Opus.
- **Задержка**: шлюз отдаёт аудио в реальном времени, буфер fifo 4 КБ (~23 мс), на клиента не больше ~200 мс очереди. Остальное зависит от сети и буфера плеера в приложении.
- **Не проверено на реальном Spotify**: я прогнал шлюз локально с фейковым источником PCM, но go-librespot с вашим аккаунтом не запускал. Точные ключи config.yml и пути в образе сверь с README go-librespot.
- Возможно, `/api/web-api/*` не пустит часть эндпоинтов Web API: у токена librespot свои ограничения. Тогда подключим отдельное приложение в Developer Dashboard.
- Порт 3678 наружу не открыт, порт 36842 привязан к 127.0.0.1.
