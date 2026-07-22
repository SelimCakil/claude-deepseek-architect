# Claude Code Çok-Sağlayıcılı Mimar Kurulumu

Claude Code'u **mimar** olarak; DeepSeek, Kimi ve Gemini'yi **developer** olarak
kullanan bir iş akışı. Claude görevleri analiz eder, bağımsız parçaları diğer
modellere paralel devreder, koordinasyonu üstlenir.

```
Sen → MD dosyası ver → Claude analiz eder
                              ↓
              Paralel mi?    Sıralı mı?
                 ↓                ↓
        DeepSeek A  DeepSeek B   Adım adım
        (Frontend)  (Backend)
                 ↓
         Claude çıktıları birleştirir → Sana sunar
```

- **Claude (Opus/Fable):** Mimar — analiz, karar, review, koordinasyon
- **DeepSeek / Kimi / Gemini:** Developer — kod üretme, test yazma, boilerplate

---

## Sağlayıcılar ve bağlantı biçimi

| Komut | Sağlayıcı | Bağlantı | Config profili |
|---|---|---|---|
| `claude` | Anthropic | doğrudan | `~/.claude` |
| `deepseek` | DeepSeek | doğrudan (`api.deepseek.com/anthropic`) | `~/.claudex/profiles/deepseek` |
| `kimi` | Moonshot Kimi | doğrudan (`api.moonshot.ai/anthropic`) | `~/.claudex/profiles/kimi` |
| `gemini` | Google Gemini | **yerel çevirmen** (claude-code-router, `127.0.0.1:3456`) | `~/.claudex/profiles/gemini` |

Her komut ayrı bir `CLAUDE_CONFIG_DIR` kullanır: oturum geçmişi, ayarlar ve MCP
tanımları birbirine karışmaz; aynı anda ayrı terminallerde çalışabilirler.
Hepsinde tek süreç vardır: yerel `claude` binary'si sadece harness'tir;
`ANTHROPIC_BASE_URL`/`ANTHROPIC_AUTH_TOKEN` ile hangi sağlayıcıya
yönlendirilirse çıkarım orada olur — Anthropic kotası harcanmaz.

API anahtarları profilde/depoda DURMAZ: `~/.claudex/.keys.ps1`
(OneDrive dışı). PowerShell profili: [`powershell-profile.ps1`](./powershell-profile.ps1)

---

## Terminal Komutları

### `<sağlayıcı>` — `deepseek` / `kimi` / `gemini`

Terminalde Claude Code'u açar, tüm API çağrıları o sağlayıcıya gider.
Komut bitince terminal ortamı eski haline döner (profildeki
`Invoke-ClaudeProvider` + `finally` bloğu — bu olmadan sağlayıcı
değişkenleri terminale sızıyordu).

### `<sağlayıcı>-code`

VS Code'daki Claude Code extension'ını o sağlayıcıya bağlar: proje dizinine
`.vscode/settings.json` içine `claudeCode.environmentVariables` yazar
(dosyadaki diğer ayarları ezmez) ve VS Code'u yeniden yükler.

### `<sağlayıcı>-code-del`

`.vscode/settings.json`'dan sağlayıcı anahtarını kaldırır; başka ayar kalmadıysa
dosyayı/klasörü temizler. Extension varsayılan Claude'a döner.

---

## `/model` davranışı (sağlayıcılar arası geçiş)

Her terminalde `/model` listesi Anthropic modellerini + aktif özel modeli
birlikte gösterir. Seçince ne olur:

| Terminal | Opus/Sonnet/Haiku seçimi |
|---|---|
| `deepseek` | ✅ Çalışır — DeepSeek endpoint'i bilinmeyen model adını tolere eder, kendi modeliyle cevaplar |
| `kimi` | ✅ Çalışır — profildeki `ANTHROPIC_DEFAULT_*_MODEL` pin'leri her rumuzu `kimi-k3`'e eşler (Moonshot da tolere eder) |
| `gemini` | ✅ Çalışır — ama ancak CCR `virtualModelProfiles` eşlemesi kurulduysa; yoksa `400 model_resolution` hatası. Eşleme **üç kademeli**: opus/fable → Pro, sonnet → Flash, haiku → Flash Lite. Claude Code adı bazen `Fusion/` önekiyle gönderir, eşleme her iki formu da içermeli. Kurulum: [`docs/ccr-gemini.md`](./docs/ccr-gemini.md) §4 |

> Not: Bu geçişler "görünürde" Anthropic modeli seçer; cevabı her zaman o
> terminalin sağlayıcısı verir. Amaç tek terminalde kalarak model rolü
> (güçlü/hızlı) seçebilmek.

---

## Köprüler — modeller arası görev devri

`~/.claude/bridges/` altındaki script'ler bir oturumdan başka modele görev
devreder. Ayrı süreç olarak çalışırlar (`claude -p`), yani görevi alan model
dosyaları gerçekten okuyup yazabilir:

```powershell
~/.claude/bridges/ask-claude.ps1   -Prompt "..." [-Model sonnet|opus] [-Mode plan] [-Dir .]
~/.claude/bridges/ask-deepseek.ps1 -Prompt "..." [-Mode plan] [-Dir .]
~/.claude/bridges/ask-kimi.ps1     -Prompt "..." [-Mode plan] [-Dir .]
~/.claude/bridges/ask-gemini.ps1   -Prompt "..." [-Mode plan] [-Dir .]
```

Kurallar:

- **Varsayılan `-Mode plan`** — salt-okunur. Dosya yazdırmak için bilinçli
  `-Mode acceptEdits` verilir.
- **Bağlamı sen taşırsın** — köprü yeni oturum açar, konuşma geçmişini görmez.
  Görevi kendi kendine yeter şekilde yaz.
- **Köprü içinden köprü çağrılamaz** (`CC_BRIDGE_DEPTH` kilidi, exit 9) —
  sonsuz devir zincirini ve kota yanmasını engeller.
- Dönen çıktıyı review et, olduğu gibi kullanıcıya aktarma.

---

## Gemini kurulumu (CCR)

Gemini'nin Anthropic-uyumlu endpoint'i yoktur; araya claude-code-router (CCR)
girer. **UI gerekmez, headless kurulum** ve tuzakların tamamı için:
**[`docs/ccr-gemini.md`](./docs/ccr-gemini.md)**

```powershell
node scripts/ccr-seed.js               # provider + gateway anahtarı + takeover kapalı
node scripts/ccr-virtual-profiles.js   # /model eşlemesi (3 kademe) + fallback zinciri
```

| Komut | Ne yapar |
|---|---|
| `ccr-durum` | router (3456) + gateway (3457) durumunu ayrı ayrı gösterir |
| `ccr-fix` | zorla tam yeniden başlatma (artakalan süreçleri de öldürür) |
| `gemini-kota` | hangi Gemini modeli **şu an** çalışıyor — CCR'ı bypass edip doğrudan Google'a sorar |
| `gemini-anahtar` | API anahtarı rotasyonu: doğrula → `.keys.ps1`'e yaz → yeniden seed → uçtan uca test |

### Bilinmesi şart olan üç şey

**1. CCR iki süreçlidir — tek port yoklamak yetmez.**
`3456` router (claude buraya bağlanır), `3458` yönetim UI, **`3457` core gateway
ve bu ayrı bir child süreç**. Gateway ölüp router 3456'da ayakta kalabiliyor;
o andan itibaren her istek `502 {"error":{"message":"fetch failed"}}` döner.
Sağlık kontrolü bu yüzden `3457/health`'i de yoklar ve ölüyse ccr'ı **tamamen
durdurup** yeniden başlatır (sadece `start` demek yetmez: 3456 dolu olduğu için
"zaten çalışıyor" deyip çıkar).

**2. Varsayılan model Flash — sebep RPD (günlük istek), istek boyutu değil.**
Tier 1 · Prepay hesabında AI Studio Rate Limit sayfasından okunan limitler
(2026-07-22):

| Model | RPM | TPM | **RPD (günlük istek)** |
|---|---|---|---|
| Gemini 3.1 **Pro** | 25 | 2M | **250** |
| Gemini 3.6 Flash | 1.000 | 2M | **10.000** |
| Gemini 3.5 Flash | 1.000 | 2M | **10.000** |
| Gemini 3.5 Flash Lite | 4.000 | 4M | **150.000** |

TPM'de Pro ile Flash aynı (2M); fark RPD'de — Pro, Flash'ın **40'ta biri**.
Claude Code ajan döngüsünde **her araç çağrısı turu ayrı bir istektir**, yani
250 istek aktif kullanımda birkaç saatte biter. RPD dolduğunda **istek
boyutundan bağımsız olarak** her çağrı 429 döner (1800 token'lık minik istek
bile) — belirti "limit sıfır" gibi görünür, yanıltıcıdır. Sayaç gece yarısı
(Pasifik saati) sıfırlanır.

Tier 2'ye çıkış: **100 USD harcama** + ilk başarılı ödemeden 3 gün sonra,
otomatik. **Bakiye/kredi yüklemek tier yükseltmez** — sayaç harcamaya bakar.

> `gemini-2.5-pro` / `gemini-2.5-flash` **emekli**: `v1` ve `v1beta`'da 404
> ("no longer available to new users"). AI Studio kota panosunda satırı görünse
> bile çağrılamaz — "2.5'e düşerim" diye bir kaçış yolu yok.

**3. `/model` üç kademeli — ve kota bitince fallback devrede.**

| `/model` | Gider | Not |
|---|---|---|
| `opus`, `fable` | `gemini-pro-latest` (3.1 Pro) | günlük 250 istek |
| `sonnet` | `gemini-flash-latest` (3.6 Flash) | günlük sürücü |
| `haiku` | `gemini-flash-lite-latest` (3.5 Flash Lite) | hızlı/ucuz |

Eskiden `sonnet` de Pro'ya gidiyordu; Pro kotası bitince `sonnet` de kırılıyordu.
Ayrıca CCR fallback zinciri açıldı (varsayılanı `mode:"off"` gelir):
Pro'nun günlük kotası **oturumun ortasında** dolarsa istek ölmez, otomatik
`flash` → `flash-lite` sırasına düşer. Canlı doğrulandı: Pro doluyken
`/model opus` isteği 429 alıp `gemini-3.6-flash`'e düştü ve 200 döndü.

> **Teşhis ayrımı:** `502 fetch failed` = CCR arızası (`ccr-fix`) ·
> `429 RESOURCE_EXHAUSTED` = Google kotası, CCR'ın suçu değil (`gemini-kota`).

---

## Gereksinimler

| Araç | Versiyon | Link |
|---|---|---|
| Node.js | 18+ | [nodejs.org](https://nodejs.org) |
| Claude Code | Güncel | [claude.ai/code](https://claude.ai/code) |
| VS Code | Güncel | [code.visualstudio.com](https://code.visualstudio.com) |
| DeepSeek API key | — | [platform.deepseek.com](https://platform.deepseek.com) |
| Kimi API key | — | [platform.kimi.ai](https://platform.kimi.ai) |
| Gemini API key | — | [aistudio.google.com/apikey](https://aistudio.google.com/apikey) |
| claude-code-router | v3+ (sadece gemini için) | `npm i -g @musistudio/claude-code-router@latest` |

---

## Kurulum

### Windows (Otomatik)

```powershell
.\setup.ps1
```

Script şunları yapar:
1. `CLAUDE.md` dosyasını `~/.claude/CLAUDE.md` konumuna kopyalar
2. `houtini-lm` MCP sunucusunu API key ile yapılandırır
3. Claude Code izinlerini ayarlar
4. PowerShell profil komutlarını kurar

### Manuel Kurulum

**1. CLAUDE.md — Global mimar talimatları**

```powershell
Copy-Item CLAUDE.md "$env:USERPROFILE\.claude\CLAUDE.md"
```

**2. MCP Sunucu — houtini-lm** (Claude içinden DeepSeek'e metin-bazlı devir)

`~/.claude/settings.json` dosyasına ekleyin:

```json
{
  "mcpServers": {
    "houtini-lm": {
      "type": "stdio",
      "command": "npx",
      "args": ["-y", "@houtini/lm"],
      "env": {
        "HOUTINI_LM_ENDPOINT_URL": "https://api.deepseek.com",
        "HOUTINI_LM_API_KEY": "YOUR_DEEPSEEK_API_KEY"
      }
    }
  }
}
```

**3. PowerShell Profil Komutları**

`powershell-profile.ps1` içeriğini PowerShell profilinize ekleyin ve
`~/.claudex/.keys.ps1` oluşturun:

```powershell
$DEEPSEEK_API_KEY = "sk-..."
$KIMI_API_KEY     = "sk-..."
$KIMI_MODEL       = "kimi-k3"
$GEMINI_API_KEY   = "..."
$CCR_WEB_AUTH_TOKEN = "<rastgele>"
$CCR_GATEWAY_KEY    = "<ccr-seed.js çıktısı>"
```

**4. CCR script'leri** (sadece `gemini` kullanacaksanız)

`scripts/` altındaki dört dosyayı profildeki `$CcrScriptDir` ile aynı klasöre
kopyalayın (varsayılan `~/.claude/bridges/ccr`) — `gemini-kota` ve
`gemini-anahtar` komutları onları oradan çağırır:

```powershell
$dst = "$HOME\.claude\bridges\ccr"
New-Item -ItemType Directory -Force $dst | Out-Null
Copy-Item scripts\ccr-seed.js, scripts\ccr-virtual-profiles.js, `
          scripts\gemini-kota.ps1, scripts\rotate-gemini-key.ps1 $dst
```

---

## Kullanım Senaryoları

| Senaryo | Komut |
|---|---|
| Terminal'de X ile çalış | `deepseek` / `kimi` / `gemini` |
| VS Code'da X'e geç | `deepseek-code` / `kimi-code` / `gemini-code` |
| VS Code'u Claude'a döndür | `*-code-del` |
| MD analizi + paralel görev | `claude` → MD ver |
| Mimar'dan modele görev devri | köprü script'leri (yukarı) |
| CCR ayakta mı / onar | `ccr-durum` / `ccr-fix` |
| Gemini kotası dolu mu | `gemini-kota` |
| Gemini anahtarını değiştir | `gemini-anahtar` |

---

## Örnek

`examples/ornek-gorev.md` dosyasını Claude'a verin ve paralel görev dağıtımını canlı görün.
