# Gemini + claude-code-router (CCR) — Headless Kurulum ve Tuzaklar

Son temiz kurulum: **2026-07-22**

Gemini, DeepSeek/Moonshot'un aksine **Anthropic-uyumlu endpoint sunmaz** (sadece
OpenAI-uyumlu `/v1beta/openai/` var). Bu yüzden Claude Code ile Gemini arasına
yerel bir çevirmen girer: [claude-code-router](https://github.com/musistudio/claude-code-router) (CCR).

```
claude (gemini profili) → 127.0.0.1:3456  router
                        → 127.0.0.1:3457  core gateway   ← AYRI CHILD SÜREÇ
                        → generativelanguage.googleapis.com
```

---

## 1. En kritik tuzak: CCR iki süreçlidir, tek port yoklamak yetmez

CCR **iki süreçlidir**. `ccr start` router'ı (3456) ve yönetim UI'sini (3458)
ayağa kaldırır; asıl upstream işini yapan core gateway (3457) **ayrı bir child
süreçtir**.

**Core gateway bir süre sonra ölebiliyor, router 3456'da AYAKTA kalıyor.**
O andan itibaren her istek şunu döner:

```json
{"error":{"message":"fetch failed"}}     // HTTP 502
```

2026-07-22'den önceki `Ensure-CcrGateway` sadece 3456'yı yokluyordu → servisi
"ayakta" görüp asla yeniden başlatmıyordu. **"Gemini sürekli hata veriyor"
şikâyetinin kök nedeni tam olarak buydu.** (Gateway child'ı elle öldürülerek
birebir yeniden üretildi; düzeltmenin arızayı kapattığı doğrulandı.)

Çözüm (uygulandı): sağlık kontrolü artık `http://127.0.0.1:3457/health`'i de
yokluyor — kimlik doğrulaması istemez, sağlıklıysa `{"status":"ok"}` döner.
Ölüyse ccr **tamamen** durdurulup yeniden başlatılır. **Sadece `start` demek
YETMEZ:** 3456 dolu olduğu için ccr "zaten çalışıyor" deyip çıkar, gateway ölü
kalır.

```powershell
# saglikli mi?
(Invoke-RestMethod "http://127.0.0.1:3457/health").status   # -> ok
```

| Komut | Ne yapar |
|---|---|
| `ccr-durum` | router (3456) + gateway (3457) durumunu ayrı ayrı gösterir, klasik arızayı adıyla söyler |
| `ccr-fix` | zorla tam yeniden başlatma (artakalan `node.exe` süreçlerini de öldürür) |
| `gemini` | başlarken zaten otomatik sağlık kontrolü + onarım yapar |

Tanımlar: [`powershell-profile.ps1`](../powershell-profile.ps1) —
`Test-CcrRouter`, `Test-CcrCoreGateway`, `Test-CcrHealthy`, `Ensure-CcrGateway`.

> **Teşhis ayrımı — ikisini karıştırma:**
> `502 fetch failed` = CCR arızası → `ccr-fix`.
> `429 RESOURCE_EXHAUSTED` = Google kotası → §5, CCR'ın suçu değil.

## 2. İkinci tuzak: "profile takeover"

CCR'ın **varsayılanı açık** gelen bir özelliği var: servis başlayınca
`~/.claude/settings.json` ve `~/.codex/config.toml`'u ele geçirip ana `claude`
komutunu kendine yönlendiriyor. Sonra provider silinirse (ya da hiç
yapılandırılmazsa) gateway `No available models` hatasıyla açılmayı
reddediyor → **ana `claude` komutu da kırılıyor**.

Çözüm: `config.sqlite` → `app_config` (key=`default`) içinde
`profile.profiles[].enabled = false` bırak. `scripts/ccr-seed.js` bunu otomatik yapar.

> Belirti: `~/.claude/settings.json` içinde `ANTHROPIC_BASE_URL: http://127.0.0.1:3456`
> ve `apiKeyHelper: ...\claude-code-router\bin\...` görüyorsan takeover aktif demektir.
> Temizlik: `ccr stop` → sqlite'ta profilleri kapat → `settings.json`'u temizle →
> **`~/.claude/cache/gateway-models.json` varsa sil** (bu da takeover kalıntısıdır,
> ana Claude Code config'ini kirletir) → `ccr ui --no-open`.

## 3. Headless kurulum (UI gerekmez)

CCR v3 provider'ları SQLite'ta tutar (`%APPDATA%\claude-code-router\config.sqlite`,
`app_config` tablosu, `key='default'` satırı, JSON blob). UI'sız kurulum:

```powershell
npm install -g @musistudio/claude-code-router@latest
ccr ui --no-open ; Start-Sleep 10 ; ccr stop      # config.sqlite semasi olussun

$env:GEMINI_API_KEY  = "..."      # anahtarlar SADECE env'den okunur
$env:CCR_GATEWAY_KEY = "sk-ccr-..."
node scripts/ccr-seed.js
node scripts/ccr-virtual-profiles.js

$env:CCR_WEB_AUTH_TOKEN = "..."
ccr start --no-open
ccr-durum        # router + gateway ikisi de AYAKTA olmali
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

### Anahtar değiştirme (rotasyon)

Gemini anahtarı `gateway.config.json`'da **düz metin** durur. Değiştirmek için:

1. https://aistudio.google.com/apikey → eskiyi sil, yeni oluştur
2. `~/.claudex/.keys.ps1` → `$GEMINI_API_KEY` güncelle
3. `ccr stop` → env'i tazele → `node scripts/ccr-seed.js` → `ccr start --no-open` → `ccr-durum`

İki ayrı **yerel** sır var, karıştırma:

| Sır | Neyi korur |
|---|---|
| `CCR_WEB_AUTH_TOKEN` | yönetim arayüzü (port 3458) |
| `CCR_GATEWAY_KEY` | ajan geçidi (port 3456); `claude` bunu `ANTHROPIC_AUTH_TOKEN` yapar |

`CCR_GATEWAY_KEY` değişirse `config.sqlite` → `APIKEYS` ile aynı olmalı
(seed script hallediyor).

## 4. /model geçişi: claude-* adlarını Gemini'ye eşleme

`gemini` terminalinde `/model` listesi Anthropic modellerini de gösterir ama
seçince Claude Code `claude-opus-4-8` gönderir → CCR `400 model_resolution`
hatası verir. (DeepSeek/Moonshot endpoint'leri bilinmeyen model adını tolere
edip kendi modeliyle cevaplar; CCR etmez.)

Çözüm: `virtualModelProfiles` ile ad eşleme — `scripts/ccr-virtual-profiles.js`:

| Gelen model adı | Yönlendiği |
|---|---|
| `claude-opus-4-8`, `claude-fable-5`, `claude-sonnet-5`, `opus`, `fable`, `sonnet` (+ `Fusion/` önekli hâlleri) | `gemini-pro-latest` |
| `claude-haiku-*`, `haiku` | `gemini-flash-latest` |

**Tuzak 1:** core normalizasyonu her sanal profilde `id` alanını zorunlu tutar
(`key` yetmez) — `id` yoksa profil **sessizce atlanır**.

**Tuzak 2:** Claude Code model adını bazen `Fusion/` önekiyle gönderir
(`Fusion/claude-opus-4-8`). `exactAliases` listeleri hem düz hem `Fusion/` /
`fusion/` önekli hâlleri içermeli, yoksa aynı `400 model_resolution` döner.

Doğrulama: yukarıdaki curl'ü `"model":"claude-opus-4-8"` ile tekrarla →
`200` ve yanıtta `"model":"gemini-3.1-pro-preview"` (sürüme göre değişir).

## 5. Model sürümleri ve ⚠️ Pro kota sınırı

`-latest` alias'ları Google'ın o anki en yenisine gider — sürüm pinlemeye
tercih edildi ki "hep son sürüm" olsun.

| Alias | 2026-07-22'de gittiği |
|---|---|
| `gemini-pro-latest` | `gemini-3.1-pro-preview` |
| `gemini-flash-latest` | `gemini-3.6-flash` |

Sabit sürüm istenirse seed'deki pinli adlar `/model` ile seçilebilir
(`gemini-3.1-pro-preview`, `gemini-3.6-flash`, `gemini-3.5-flash`).

### ⚠️ Varsayılan neden Flash?

Hesabın Gemini kotası **Pro modelinde çok düşük**. 2026-07-22 ölçümü — **CCR
tamamen devre dışı bırakılıp doğrudan Google API'sine** yapıldı, yani bu CCR'ın
suçu değil:

| Model | ~2k token istek | ~5k token | ~25k token |
|---|---|---|---|
| `gemini-pro-latest` | ✅ 200 | ❌ 429 | ❌ 429 |
| `gemini-flash-latest` | ✅ 200 | ✅ 200 | ✅ 200 |
| `gemini-flash-lite-latest` | ✅ 200 | ✅ 200 | ✅ 200 |

Claude Code'un **sistem promptu tek başına ~25k token**. Yani Pro modeli bu
kotayla Claude Code'da **her istekte** `429 RESOURCE_EXHAUSTED` verir.

Bu yüzden varsayılan Flash'a alındı (`powershell-profile.ps1` → `gemini`):

```
ANTHROPIC_MODEL            = gemini,gemini-flash-latest
ANTHROPIC_SMALL_FAST_MODEL = gemini,gemini-flash-lite-latest
```

**Bu bir yapılandırma hatası değil, Google tarafındaki kota seviyesidir** —
CCR'ı ne kadar temiz kurarsan kur değişmez.

Pro'yu açmak istersen: https://aistudio.google.com/apikey → projenin
faturalandırmasını/tier'ını yükselt. Sonra `gemini` terminalinde `/model` ile
`opus`/`sonnet` seç → `gemini-pro-latest`'e gider (eşleme §4'te hazır).

Güncel model listesini çekmek için:

```powershell
curl.exe -s "https://generativelanguage.googleapis.com/v1beta/models?key=$env:GEMINI_API_KEY&pageSize=200"
```

## 6. Diğer notlar

- Yeni Gemini modelleri **"thinking" modeldir**: düşük `max_tokens`'ta tüm bütçe
  düşünceye gider, boş yanıt döner → CCR bunu `502 response_parse` sayar.
  Test ederken `max_tokens` en az ~1024 ver; gerçek kullanımda sorun olmaz.
- CCR servisi reboot'ta kendiliğinden başlamaz; profildeki `Ensure-CcrGateway`
  `gemini` komutu çalışınca gerektiğinde başlatır. Elle: `ccr-fix`.
- PowerShell'de `Start-Process ccr` **yazma**: `ccr.ps1`, `ccr.cmd`'den önce
  çözülür ve Start-Process `.ps1`'i çalıştırmak yerine editörde açar. `ccr.cmd`
  yaz.
- Yönetim UI'si: `service.json` içindeki token'lı URL (port 3458) — `ccr ui`.
- `claude` binary'si burada sadece harness — Anthropic'e istek gitmez,
  Claude kotası harcanmaz.
