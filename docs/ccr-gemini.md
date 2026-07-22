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

`ccr-virtual-profiles.js`: `/model` ad eşlemesini (üç kademe, §4) **ve**
`Router.fallback` zincirini yazar. İkisi de aynı `app_config` satırında durur,
bu yüzden seed'den **sonra** çalıştırılmalı.

Doğrulama:

```powershell
curl.exe -s http://127.0.0.1:3456/v1/messages -H "x-api-key: $env:CCR_GATEWAY_KEY" `
  -H "anthropic-version: 2023-06-01" -H "Content-Type: application/json" `
  -d '{"model":"gemini,gemini-flash-latest","max_tokens":1024,"messages":[{"role":"user","content":"OK de"}]}'
```

### Anahtar değiştirme (rotasyon)

Gemini anahtarı `gateway.config.json`'da **düz metin** durur. Rotasyonun beş
adımı da otomatik: `scripts/rotate-gemini-key.ps1` (profilde `gemini-anahtar`).

1. https://aistudio.google.com/apikey → eskiyi sil, yeni oluştur
2. Script'i çalıştır — anahtarı **gizli** sorar, ekranda görünmez ve
   PSReadLine geçmişine düşmez:

```powershell
gemini-anahtar                  # gizli soru (onerilen)
gemini-anahtar -FromClipboard   # panodan
```

Script sırayla: **doğrular** (`models.list` + gerçek `generateContent` çağrısı)
→ `.keys.ps1`'i yedekleyip **yazar** → CCR'ı **yeniden seed** eder (provider +
sanal profiller + fallback) → servisi başlatıp `3456`/`3457` sağlığını bekler →
gateway üzerinden **uçtan uca test** eder.

> Doğrulama önce yapılır: yeni anahtar geçersizse `.keys.ps1` **hiç
> değiştirilmez**, yani çalışan kurulum bozulmaz. Her yazımdan önce
> `~/.claude/backups/keys-<tarih>.ps1` yedeği alınır.

Elle yapmak gerekirse: `ccr stop` → env'i tazele → `node scripts/ccr-seed.js`
→ `node scripts/ccr-virtual-profiles.js` → `ccr start --no-open` → `ccr-durum`.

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

Çözüm: `virtualModelProfiles` ile ad eşleme — `scripts/ccr-virtual-profiles.js`.

**Üç kademeli merdiven** (2026-07-22'de düzeltildi):

| `/model` seçimi | Gelen model adı (+ `Fusion/` önekli hâlleri) | Yönlendiği |
|---|---|---|
| `opus`, `fable` | `claude-opus-4-8`, `claude-fable-5` | `gemini-pro-latest` (3.1 Pro) |
| `sonnet` | `claude-sonnet-5` | `gemini-flash-latest` (3.6 Flash) |
| `haiku` | `claude-haiku-4-5*` | `gemini-flash-lite-latest` (3.5 Flash Lite) |

> **Neden değişti:** eskiden `sonnet` de Pro'ya gidiyordu. Pro'nun **günlük**
> istek limiti dolunca (§5) `sonnet` de 429 veriyordu — güçlü modelin kotası
> bitince orta model de kırık oluyordu. Artık yalnız `opus`/`fable` Pro'ya
> gider; Pro kapalıyken `sonnet` ve `haiku` çalışır durumda kalır.

**Tuzak 1:** core normalizasyonu her sanal profilde `id` alanını zorunlu tutar
(`key` yetmez) — `id` yoksa profil **sessizce atlanır**.

**Tuzak 2:** Claude Code model adını bazen `Fusion/` önekiyle gönderir
(`Fusion/claude-opus-4-8`). `exactAliases` listeleri hem düz hem `Fusion/` /
`fusion/` önekli hâlleri içermeli, yoksa aynı `400 model_resolution` döner.

Doğrulama: yukarıdaki curl'ü `"model":"claude-opus-4-8"` ile tekrarla →
`200` ve yanıtta `"model":"gemini-3.1-pro-preview"` (sürüme göre değişir).

### Fallback zinciri — kota oturumun ortasında bitince

CCR'ın fallback'i **varsayılan olarak kapalıdır** (`mode: "off"`). Kapalıyken
Pro'nun günlük kotası iş ortasında dolduğunda Claude Code o anda `429` alıp
ölür. `ccr-virtual-profiles.js` zinciri açar:

```js
cfg.Router = cfg.Router || {};
cfg.Router.fallback = {
  mode: 'model-chain',
  models: ['gemini/gemini-flash-latest', 'gemini/gemini-flash-lite-latest'],
  retryCount: 1
};
```

- `mode` değerleri (CCR bundle'ından): `"off"` | `"retry"` | `"model-chain"`.
- `models` girdileri `provider/model` biçiminde **ve** `Providers[].models`
  içinde tanımlı olmalı; değilse CCR girdiyi **sessizce listeden düşürür**.
- Zincir `Router` seviyesine yazılır: `virtualModelProfiles[].baseModel`
  yalnızca `fixed` / `request` destekler, oraya zincir yazılamaz.

**Canlı doğrulandı:** Pro kotası doluyken `/model opus` isteği `429` aldı,
otomatik `gemini-3.6-flash`'e düştü ve `200` döndü — oturum kesilmedi.

## 5. Model sürümleri ve ⚠️ Pro kota sınırı

`-latest` alias'ları Google'ın o anki en yenisine gider — sürüm pinlemeye
tercih edildi ki "hep son sürüm" olsun.

| Alias | 2026-07-22'de gittiği |
|---|---|
| `gemini-pro-latest` | `gemini-3.1-pro-preview` |
| `gemini-flash-latest` | `gemini-3.6-flash` |
| `gemini-flash-lite-latest` | `gemini-3.5-flash-lite` |

Sabit sürüm istenirse seed'deki pinli adlar `/model` ile seçilebilir
(`gemini-3.1-pro-preview`, `gemini-3.6-flash`, `gemini-3.5-flash`).

> **⚠️ Gemini 2.5 emekli — kaçış yolu değil.** `gemini-2.5-pro` ve
> `gemini-2.5-flash` artık **çağrılamıyor**: hem `v1` hem `v1beta` üzerinde
> `HTTP 404` + *"This model is no longer available to new users"*. Tarihli
> varyantlar da (`gemini-2.5-pro-preview-06-05` vb.) 404. `gemini-3-pro-preview`
> de aynı şekilde 404. AI Studio kota panosunda 2.5 Pro satırı **görünse bile**
> çağrılabilir değildir — o sadece eski kota kaydıdır. Yani "Pro kotası bitti,
> 2.5 Pro'ya düşerim" diye bir seçenek **yok**; seed'deki model listesine
> 2.5 adları eklenmemeli.

### ⚠️ Asıl darboğaz: RPD (günlük istek sayısı), TPM değil

> Bu bölümün ilk sürümü hatalıydı: "Pro büyük istekleri kaldıramıyor, ~5k
> token'da 429" deniyordu. **Teşhis eksikti.** Gerçek sınır istek *boyutu*
> değil, **günlük istek sayısı**.

Tier 1 · Prepay hesabında AI Studio Rate Limit sayfasından okunan gerçek
limitler (2026-07-22):

| Model | RPM | TPM | **RPD (günlük istek)** |
|---|---|---|---|
| Gemini 3.1 **Pro** | 25 | 2M | **250** |
| Gemini 3.6 Flash | 1.000 | 2M | **10.000** |
| Gemini 3.5 Flash | 1.000 | 2M | **10.000** |
| Gemini 3.5 Flash Lite | 4.000 | 4M | **150.000** |

TPM tarafında Pro ile Flash **aynı** (2M). Fark RPD'de: Pro'nun günlük limiti
Flash'ın **40'ta biri**. Claude Code ajan döngüsünde **her araç çağrısı turu
ayrı bir istektir** — 250 istek aktif kullanımda **birkaç saatte** biter.
Ölçüm anında hesabın Pro satırı **251/250** ile dolmuştu.

RPD dolduğunda **istek boyutundan bağımsız olarak** her çağrı 429 döner —
1800 token'lık minik bir istek bile. Belirti bu yüzden "limit sıfırlanmış"
gibi görünür ve yanıltıcıdır. RPD **gece yarısı (Pasifik saati)** sıfırlanır.

Bu yüzden Pro günlük sürücü olamaz; varsayılan Flash
(`powershell-profile.ps1` → `gemini`):

```
ANTHROPIC_MODEL            = gemini,gemini-flash-latest
ANTHROPIC_SMALL_FAST_MODEL = gemini,gemini-flash-lite-latest
```

**Bu bir yapılandırma hatası değil, Google tarafındaki kotadır** — CCR'ı ne
kadar temiz kurarsan kur değişmez. 429'un CCR'dan değil Google'dan geldiği,
CCR tamamen bypass edilerek doğrulandı (`gemini-kota` komutu bunu her an
tekrarlar).

**Pro'yu gerçekten kullanmak için:**

- **Seçici kullan:** varsayılan Flash kalsın, zor bir iş için `/model opus`.
  250 istek/gün birkaç derin göreve yeter; bitince fallback zinciri (§4)
  oturumu Flash'la sürdürür.
- **Kalıcı çözüm — Tier 2:** 100 USD *harcama* + ilk başarılı ödemeden 3 gün
  sonra **otomatik** yükselir. **Kredi/bakiye yüklemek tier yükseltmez** —
  sayaç harcamaya bakar. "Ödeme yaptım ama hâlâ Tier 1" durumunun sebebi budur.
- **Kontrol:** https://aistudio.google.com/rate-limit → Gemini 3 Pro satırı;
  RPD çubuğu kırmızı/dolu ise teşhis budur.

### Teşhis: hangi model şu an gerçekten çalışıyor?

```powershell
gemini-kota        # scripts/gemini-kota.ps1 — CCR'i bypass eder, dogrudan Google'a sorar
```

Üç kademeyi (Pro / Flash / Flash Lite) tek tek dener, hangisinin açık olduğunu
ve 429 alanı ayrı ayrı gösterir. CCR devrede olmadığı için sonuç net: 429
geliyorsa suçlu kotadır, CCR değil.

| Belirti | Suçlu | Ne yap |
|---|---|---|
| `502 fetch failed` | CCR (gateway ölü) | `ccr-fix` |
| `429` her istek boyutunda | Google RPD dolu | `gemini-kota` → ertesi gün ya da Tier 2 |
| `404 no longer available` | Emekli model (2.5 ailesi) | model listesinden çıkar |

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
