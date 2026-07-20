# Gemini + claude-code-router (CCR) — Headless Kurulum ve Tuzaklar

Gemini, DeepSeek/Moonshot'un aksine **Anthropic-uyumlu endpoint sunmaz** (sadece
OpenAI-uyumlu `/v1beta/openai/` var). Bu yüzden Claude Code ile Gemini arasına
yerel bir çevirmen girer: [claude-code-router](https://github.com/musistudio/claude-code-router) (CCR).

```
claude (gemini profili) → http://127.0.0.1:3456 (CCR) → generativelanguage.googleapis.com
```

---

## 1. En kritik tuzak: "profile takeover"

CCR'ın **varsayılanı açık** gelen bir özelliği var: servis başlayınca
`~/.claude/settings.json` ve `~/.codex/config.toml`'u ele geçirip ana `claude`
komutunu kendine yönlendiriyor. Sonra provider silinirse (ya da hiç
yapılandırılmazsa) gateway `No available models` hatasıyla açılmayı
reddediyor → **ana `claude` komutu da kırılıyor**.

Çözüm: `config.sqlite` → `app_config` (key=`default`) içinde
`profile.profiles[].enabled = false` bırak. `scripts/ccr-seed.js` bunu otomatik yapar.

> Belirti: `~/.claude/settings.json` içinde `ANTHROPIC_BASE_URL: http://127.0.0.1:3456`
> ve `apiKeyHelper: ...\claude-code-router\bin\...` görüyorsan takeover aktif demektir.
> `ccr stop` → sqlite'ta profilleri kapat → settings.json'u temizle → `ccr ui --no-open`.

## 2. Headless kurulum (UI gerekmez)

CCR v3 provider'ları SQLite'ta tutar (`%APPDATA%\claude-code-router\config.sqlite`,
`app_config` tablosu, `key='default'` satırı, JSON blob). UI'sız kurulum:

```powershell
npm install -g @musistudio/claude-code-router
ccr ui --no-open        # şema oluşsun
ccr stop
$env:GEMINI_API_KEY = "..."
node scripts/ccr-seed.js
ccr ui --no-open        # gateway.config.json sqlite'tan üretilir
```

`ccr-seed.js`: Gemini provider'ı (iki capability: `gemini_generate_content` +
`gemini_interactions`), gateway API anahtarını (`APIKEYS`) ve takeover-kapalı
ayarı yazar. Dönen `CCR_GATEWAY_KEY` değerini `.keys.ps1`'e yazın.

Doğrulama:

```powershell
curl.exe -s http://127.0.0.1:3456/v1/messages -H "x-api-key: $env:CCR_GATEWAY_KEY" `
  -H "anthropic-version: 2023-06-01" -H "Content-Type: application/json" `
  -d '{"model":"gemini,gemini-flash-latest","max_tokens":1024,"messages":[{"role":"user","content":"OK de"}]}'
```

## 3. /model geçişi: claude-* adlarını Gemini'ye eşleme

`gemini` terminalinde `/model` listesi Anthropic modellerini de gösterir ama
seçince Claude Code `claude-opus-4-8` gönderir → CCR `400 model_resolution`
hatası verir. (DeepSeek/Moonshot endpoint'leri bilinmeyen model adını tolere
edip kendi modeliyle cevaplar; CCR etmez.)

Çözüm: `virtualModelProfiles` ile ad eşleme — `scripts/ccr-virtual-profiles.js`:

| Gelen model adı | Yönlendiği |
|---|---|
| `claude-opus-4-8`, `claude-fable-5`, `claude-sonnet-5`, `opus`, `fable`, `sonnet` | `gemini-pro-latest` |
| `claude-haiku-*`, `haiku` | `gemini-flash-latest` |

**Tuzak:** core normalizasyonu her sanal profilde `id` alanını zorunlu tutar
(`key` yetmez) — `id` yoksa profil **sessizce atlanır**.

Doğrulama: yukarıdaki curl'ü `"model":"claude-opus-4-8"` ile tekrarla →
`200` ve yanıtta `"model":"gemini-3.1-pro-preview"` (sürüme göre değişir).

## 4. Diğer notlar

- `gemini-pro-latest` / `gemini-flash-latest` "latest" alias'larıdır; Google'ın
  o anki modeline gider (2026-07 itibarıyla 3.1-pro-preview / 3.5-flash).
- Yeni Gemini modelleri "thinking" modeldir: düşük `max_tokens`'ta tüm bütçe
  düşünceye gider, boş yanıt döner → CCR bunu `502 response_parse` sayar.
  Gerçek kullanımda (Claude Code binlerce token ister) sorun olmaz.
- CCR servisi reboot'ta kendiliğinden başlamaz; profildeki `Ensure-CcrGateway`
  `gemini` komutu çalışınca gerektiğinde başlatır. Elle: `ccr ui --no-open` /
  `ccr stop`.
- Yönetim UI'si: `service.json` içindeki token'lı URL (port 3458) — `ccr ui`.
