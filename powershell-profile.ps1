# ═══════════════════════════════════════════════════════════════════════════════
#  Claude Code - cok saglayicili terminal komutlari
#
#    claude    -> Anthropic       (config: ~/.claude)
#    deepseek  -> DeepSeek        (config: ~/.claudex/profiles/deepseek)
#    kimi      -> Moonshot Kimi   (config: ~/.claudex/profiles/kimi)
#    gemini    -> Google Gemini   (config: ~/.claudex/profiles/gemini, yerel
#                 claude-code-router (ccr) cevirmeni uzerinden - Gemini'nin
#                 DeepSeek/Kimi gibi native Anthropic-uyumlu endpoint'i yok)
#
#  Her komut ayri bir CLAUDE_CONFIG_DIR kullanir: oturum gecmisi, ayarlar ve MCP
#  tanimlari birbirine karismaz. Ayni anda ayri terminallerde calisabilirler.
#  Hepsinde de tek surec: yerel "claude" binary'si (Anthropic'in acik kaynakli
#  terminal kabugu) sadece harness'tir; ANTHROPIC_BASE_URL/AUTH_TOKEN ile hangi
#  saglayiciya yonlendirilirse cikarim orada olur - Anthropic sunucularina hic
#  istek gitmez, Claude aboneligi/kotasi harcanmaz.
#
#  API anahtarlari BU DOSYADA DEGIL -> C:\Users\aydnc\.claudex\.keys.ps1
#  (bu dosya OneDrive'a senkronlaniyor, anahtar burada durmamali)
#
#  Yedek: Microsoft.PowerShell_profile.ps1.bak-2026-07-18
# ═══════════════════════════════════════════════════════════════════════════════

# ── Anahtarlari yukle ─────────────────────────────────────────────────────────
$CcKeyFile = Join-Path $HOME ".claudex\.keys.ps1"
if (Test-Path $CcKeyFile) {
    . $CcKeyFile
} else {
    Write-Host "[uyari] Anahtar dosyasi bulunamadi: $CcKeyFile" -ForegroundColor Yellow
    Write-Host "        deepseek / kimi komutlari calismaz." -ForegroundColor Yellow
}

# Bu profilin yonettigi TUM ortam degiskenleri.
# Saglayici degistirirken hepsi once temizlenir, komut bitince eski haline doner.
$CcManagedEnv = @(
    'CLAUDE_CONFIG_DIR'
    'ANTHROPIC_BASE_URL'
    'ANTHROPIC_AUTH_TOKEN'
    'ANTHROPIC_API_KEY'
    'ANTHROPIC_MODEL'
    'ANTHROPIC_SMALL_FAST_MODEL'
    'ANTHROPIC_DEFAULT_OPUS_MODEL'
    'ANTHROPIC_DEFAULT_SONNET_MODEL'
    'ANTHROPIC_DEFAULT_HAIKU_MODEL'
    'ANTHROPIC_DEFAULT_FABLE_MODEL'
    'CLAUDE_CODE_SUBAGENT_MODEL'
    'ENABLE_TOOL_SEARCH'
    'CLAUDE_CODE_AUTO_COMPACT_WINDOW'
)

# ── Ortak calistirici ─────────────────────────────────────────────────────────
#  Saglayiciyi kurar, claude'u calistirir, TERMINALI ESKI HALINE DONDURUR.
#  finally blogu kritik: bu olmadan `deepseek` calistirip ciktiktan sonra ayni
#  terminalde `claude` yazinca hala DeepSeek'e gidiyordun.
function Invoke-ClaudeProvider {
    param(
        [Parameter(Mandatory)][hashtable]$EnvVars,
        [string[]]$ClaudeArgs = @()
    )

    $saved = @{}
    foreach ($n in $CcManagedEnv) {
        $saved[$n] = [Environment]::GetEnvironmentVariable($n, 'Process')
    }

    try {
        # temiz sayfa: onceki saglayicidan kalan hicbir sey sizmasin
        foreach ($n in $CcManagedEnv) {
            [Environment]::SetEnvironmentVariable($n, $null, 'Process')
        }
        foreach ($n in $EnvVars.Keys) {
            [Environment]::SetEnvironmentVariable($n, $EnvVars[$n], 'Process')
        }

        claude @ClaudeArgs
    }
    finally {
        foreach ($n in $CcManagedEnv) {
            [Environment]::SetEnvironmentVariable($n, $saved[$n], 'Process')
        }
    }
}

function Test-CcKey {
    param([string]$Key, [string]$Label)
    if ([string]::IsNullOrWhiteSpace($Key)) {
        Write-Host "[hata] $Label anahtari yok. Duzenle: $CcKeyFile" -ForegroundColor Red
        return $false
    }
    return $true
}

# ── deepseek ──────────────────────────────────────────────────────────────────
function deepseek {
    if (-not (Test-CcKey $DEEPSEEK_API_KEY "DeepSeek")) { return }
    Invoke-ClaudeProvider -ClaudeArgs $args -EnvVars @{
        CLAUDE_CONFIG_DIR          = "$HOME\.claudex\profiles\deepseek"
        ANTHROPIC_BASE_URL         = "https://api.deepseek.com/anthropic"
        ANTHROPIC_AUTH_TOKEN       = $DEEPSEEK_API_KEY
        ANTHROPIC_MODEL            = "deepseek-v4-pro"
        ANTHROPIC_SMALL_FAST_MODEL = "deepseek-v4-flash"
    }
}

# ── kimi ──────────────────────────────────────────────────────────────────────
#  Tum model rumuzlari (opus/sonnet/haiku/fable) Kimi'ye baglanir; /model ile ne
#  secilirse secilsin Anthropic'e gitmez. "kimi terminalinde sadece kimi" sarti.
function kimi {
    if (-not (Test-CcKey $KIMI_API_KEY "Kimi")) { return }
    $m = if ([string]::IsNullOrWhiteSpace($KIMI_MODEL)) { "kimi-k3" } else { $KIMI_MODEL }
    Invoke-ClaudeProvider -ClaudeArgs $args -EnvVars @{
        CLAUDE_CONFIG_DIR               = "$HOME\.claudex\profiles\kimi"
        ANTHROPIC_BASE_URL              = "https://api.moonshot.ai/anthropic"
        ANTHROPIC_AUTH_TOKEN            = $KIMI_API_KEY
        ANTHROPIC_MODEL                 = $m
        ANTHROPIC_SMALL_FAST_MODEL      = $m
        ANTHROPIC_DEFAULT_OPUS_MODEL    = $m
        ANTHROPIC_DEFAULT_SONNET_MODEL  = $m
        ANTHROPIC_DEFAULT_HAIKU_MODEL   = $m
        ANTHROPIC_DEFAULT_FABLE_MODEL   = $m
        CLAUDE_CODE_SUBAGENT_MODEL      = $m
        ENABLE_TOOL_SEARCH              = "false"   # Kimi dokumani sart kosuyor
        CLAUDE_CODE_AUTO_COMPACT_WINDOW = "1048576" # 1M context
    }
}

# ── gemini ──────────────────────────────────────────────────────────────────
#  Gemini, DeepSeek/Kimi gibi Anthropic-uyumlu bir endpoint SUNMUYOR (kendi
#  API'si tamamen farkli bir sozlesme). Bu yuzden araya yerel bir cevirmen
#  giriyor: claude-code-router (ccr, npm: @musistudio/claude-code-router).
#  ccr, Anthropic formatindaki istegi alip Gemini'nin kendi API'sine cevirir.
#
#  Iki AYRI yerel sir var, karistirma:
#    CCR_WEB_AUTH_TOKEN -> ccr'in YONETIM arayuzunu (ccr ui, port 3458) korur.
#    CCR_GATEWAY_KEY     -> ccr'in AJAN GECIDINI (port 3456) korur; claude'un
#                           ANTHROPIC_AUTH_TOKEN'i olarak gonderilir.
#  Kurulum (son temiz kurulum 2026-07-22): provider + gateway anahtari headless olarak dogrudan
#  config.sqlite'a yazildi (UI gerekmez). KRITIK: config.sqlite'ta
#  profile.profiles[].enabled=false olmali; true kalirsa ccr, ~/.claude/
#  settings.json ve ~/.codex/config.toml'u ele gecirip ana claude komutunu
#  bozuyor (20-07'deki cokmenin sebebi buydu).
#  Detay: docs/ccr-gemini.md
#
#  CCR IKI SURECLIDIR — bu kurulumun en onemli tuzagi:
#    3456 = router (claude buraya baglanir)   3458 = yonetim UI
#    3457 = core gateway (asil upstream isini yapan AYRI child surec)
#  Core gateway cocugu bir sure sonra olebiliyor; router 3456'da AYAKTA kalir.
#  O andan itibaren her istek `502 {"error":{"message":"fetch failed"}}` doner.
#  Eski saglik kontrolu sadece 3456'yi yokluyordu -> "ayakta" gorup asla yeniden
#  baslatmiyordu; "gemini surekli hata veriyor" sikayetinin sebebi tam olarak buydu.
#  Cozum: 3457/health de yoklanir, olu ise ccr TAMAMEN durdurulup yeniden baslatilir.

# Teshis: hangi parcanin olu oldugunu tek bakista gosterir.
function Test-CcrRouter {
    try { $null = Invoke-WebRequest -Uri "http://127.0.0.1:3456/" -UseBasicParsing -TimeoutSec 2 -ErrorAction Stop; return $true }
    catch { return $false }
}
function Test-CcrCoreGateway {
    try { return ((Invoke-RestMethod -Uri "http://127.0.0.1:3457/health" -TimeoutSec 3 -ErrorAction Stop).status -eq 'ok') }
    catch { return $false }
}

function Test-CcrHealthy {
    if (-not (Test-CcrRouter))      { return $false }
    if (-not (Test-CcrCoreGateway)) { return $false }
    return $true
}

function Ensure-CcrGateway {
    if (Test-CcrHealthy) { return $true }

    # Yarim ayakta kalmis surec varsa once TAM durdur: 3456 dolu oldugu icin
    # yeni "start" komutu "zaten calisiyor" deyip cikar, gateway olu kalirdi.
    & ccr.cmd stop *> $null
    Start-Sleep -Seconds 2

    $env:CCR_WEB_AUTH_TOKEN = $CCR_WEB_AUTH_TOKEN
    # NOT: "ccr" yazilmasin — PS komut cozumlemesinde ccr.ps1, ccr.cmd'den
    # once gelir ve Start-Process .ps1'i Notepad'de ACAR (calistirmaz).
    Start-Process -WindowStyle Hidden -FilePath "ccr.cmd" -ArgumentList "start","--no-open"

    foreach ($i in 1..25) {
        Start-Sleep -Seconds 1
        if (Test-CcrHealthy) { return $true }
    }
    Write-Host "[hata] CCR gateway ayaga kalkmadi (3456 router / 3457 gateway)." -ForegroundColor Red
    Write-Host "       Teshis: ccr-durum   |   Onarim: ccr-fix" -ForegroundColor Yellow
    return $false
}

function ccr-durum {
    $router  = Test-CcrRouter
    $gateway = Test-CcrCoreGateway
    Write-Host ("  router  (3456) : " + $(if ($router)  { "AYAKTA" } else { "OLU" })) -ForegroundColor $(if ($router)  { "Green" } else { "Red" })
    Write-Host ("  gateway (3457) : " + $(if ($gateway) { "AYAKTA" } else { "OLU" })) -ForegroundColor $(if ($gateway) { "Green" } else { "Red" })
    if ($router -and -not $gateway) {
        Write-Host "  -> Klasik ariza: router ayakta ama gateway olu. Her istek 502 doner. 'ccr-fix' calistir." -ForegroundColor Yellow
    }
}

# ── Gemini yardimci komutlari ────────────────────────────────────────────────
#  Bu iki komut depodaki scripts/*.ps1 dosyalarini cagirir. Asagidaki yol,
#  scripts/ icindeki PS dosyalarini nereye kopyaladiginiza gore ayarlanir
#  (varsayilan: ~/.claude/bridges/ccr). ccr-seed.js ve ccr-virtual-profiles.js
#  de ayni klasorde olmali - rotasyon script'i onlari yanindan calistirir.
$CcrScriptDir = Join-Path $HOME ".claude\bridges\ccr"

# Hangi Gemini modeli SU AN calisiyor? (dogrudan Google'a sorar, CCR bypass)
# 429 goruyorsan suclu CCR mi Google kotasi mi - tek bakista ayirir.
function gemini-kota { & (Join-Path $CcrScriptDir "gemini-kota.ps1") @args }

# Gemini API anahtarini degistir (dogrula -> yaz -> yeniden seed -> uctan uca test).
# Anahtar gizli sorulur; ekranda gorunmez, PSReadLine gecmisine dusmez.
function gemini-anahtar { & (Join-Path $CcrScriptDir "rotate-gemini-key.ps1") @args }

# Onarim: zorla tam yeniden baslatma (artik surecleri de oldurur).
function ccr-fix {
    & ccr.cmd stop *> $null
    Start-Sleep -Seconds 2
    Get-CimInstance Win32_Process -Filter "Name='node.exe'" |
        Where-Object { $_.CommandLine -like '*claude-code-router*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 1
    if (Ensure-CcrGateway) { Write-Host "[ok] CCR saglikli." -ForegroundColor Green; ccr-durum }
}

function gemini {
    if (-not (Test-CcKey $GEMINI_API_KEY "Gemini")) { return }
    if ([string]::IsNullOrWhiteSpace($CCR_GATEWAY_KEY)) {
        Write-Host "[hata] CCR_GATEWAY_KEY ayarli degil." -ForegroundColor Red
        Write-Host "       Once 'ccr ui' ile Gemini provider'i kur, Server sekmesindeki" -ForegroundColor Red
        Write-Host "       gateway anahtarini $CcKeyFile icindeki CCR_GATEWAY_KEY'e yaz." -ForegroundColor Red
        return
    }
    if (-not (Ensure-CcrGateway)) { return }
    # VARSAYILAN FLASH — bilincli tercih, keyfi degil:
    #   Darbogaz istek BOYUTU degil, GUNLUK ISTEK SAYISI (RPD). Tier 1'de
    #   Gemini 3.1 Pro = 250 istek/gun; Flash = 10.000. TPM ikisinde de 2M.
    #   Claude Code ajan dongusunde her arac cagrisi turu ayri bir istektir,
    #   yani 250 istek aktif kullanimda birkac saatte biter. RPD dolunca
    #   istek boyutundan BAGIMSIZ olarak her cagri 429 doner.
    #   Zor bir is icin: /model opus (-> Pro). Kota biterse CCR fallback
    #   zinciri istegi Flash'a dusurur, oturum olmez.
    #   Durum kontrolu: gemini-kota   |   Ayrinti: docs/ccr-gemini.md §5
    Invoke-ClaudeProvider -ClaudeArgs $args -EnvVars @{
        CLAUDE_CONFIG_DIR          = "$HOME\.claudex\profiles\gemini"
        ANTHROPIC_BASE_URL         = "http://127.0.0.1:3456"
        ANTHROPIC_AUTH_TOKEN       = $CCR_GATEWAY_KEY
        ANTHROPIC_MODEL            = "gemini,gemini-flash-latest"
        ANTHROPIC_SMALL_FAST_MODEL = "gemini,gemini-flash-lite-latest"
    }
}

# ═══════════════════════════════════════════════════════════════════════════════
#  VS Code sohbet paneli (claude-code eklentisi) - proje bazli saglayici
# ═══════════════════════════════════════════════════════════════════════════════

function Save-VSCodeFiles {
    $wsh = New-Object -ComObject WScript.Shell
    $wsh.AppActivate("Visual Studio Code")
    Start-Sleep -Milliseconds 300
    $wsh.SendKeys("^k")
    Start-Sleep -Milliseconds 100
    $wsh.SendKeys("s")
}

# .vscode/settings.json'i EZMEZ - sadece claudeCode.environmentVariables anahtarini
# ekler/gunceller, diger ayarlarin yerinde kalir.
function Set-CodeProvider {
    param(
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][hashtable]$EnvVars
    )

    $vscodeDir    = Join-Path (Get-Location) ".vscode"
    $settingsFile = Join-Path $vscodeDir "settings.json"

    if (-not (Test-Path $vscodeDir)) {
        New-Item -ItemType Directory -Force $vscodeDir | Out-Null
    }

    $settings = [ordered]@{}
    if (Test-Path $settingsFile) {
        $raw = Get-Content $settingsFile -Raw
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            try {
                $existing = $raw | ConvertFrom-Json
                foreach ($p in $existing.PSObject.Properties) { $settings[$p.Name] = $p.Value }
            } catch {
                Write-Host "[hata] $settingsFile okunamadi (bozuk JSON ya da yorum satiri?)." -ForegroundColor Red
                Write-Host "       Dosyaya DOKUNMUYORUM. Elle duzelt ya da tasi." -ForegroundColor Red
                return
            }
        }
    }

    $settings['claudeCode.environmentVariables'] = $EnvVars
    $settings | ConvertTo-Json -Depth 10 | Out-File -FilePath $settingsFile -Encoding utf8
    Write-Host "$Label aktif: $settingsFile" -ForegroundColor Green

    Save-VSCodeFiles
    Start-Sleep -Milliseconds 500
    code -r .
}

function Remove-CodeProvider {
    $vscodeDir    = Join-Path (Get-Location) ".vscode"
    $settingsFile = Join-Path $vscodeDir "settings.json"

    if (-not (Test-Path $settingsFile)) {
        Write-Host ".vscode\settings.json bulunamadi, yapilacak bir sey yok." -ForegroundColor Gray
    } else {
        try {
            $settings = Get-Content $settingsFile -Raw | ConvertFrom-Json
        } catch {
            Write-Host "[hata] settings.json okunamadi, dokunmuyorum." -ForegroundColor Red
            return
        }

        if ($settings.PSObject.Properties.Name -contains "claudeCode.environmentVariables") {
            $settings.PSObject.Properties.Remove("claudeCode.environmentVariables")
            $remaining = @($settings.PSObject.Properties.Name)

            if ($remaining.Count -eq 0) {
                Remove-Item $settingsFile -Force
                if ((Get-ChildItem $vscodeDir -Force | Measure-Object).Count -eq 0) {
                    Remove-Item $vscodeDir -Force
                    Write-Host ".vscode klasoru bosaldi, silindi." -ForegroundColor Gray
                } else {
                    Write-Host "settings.json silindi (.vscode diger dosyalari korundu)." -ForegroundColor Green
                }
            } else {
                $settings | ConvertTo-Json -Depth 10 | Out-File -FilePath $settingsFile -Encoding utf8
                Write-Host "Saglayici ayari kaldirildi, diger ayarlar korundu." -ForegroundColor Green
            }
        } else {
            Write-Host "settings.json'da saglayici ayari yok, yapilacak bir sey yok." -ForegroundColor Gray
        }
    }

    Save-VSCodeFiles
    Start-Sleep -Milliseconds 500
    code -r .
}

function deepseek-code {
    if (-not (Test-CcKey $DEEPSEEK_API_KEY "DeepSeek")) { return }
    Set-CodeProvider -Label "DeepSeek" -EnvVars @{
        "CLAUDE_CONFIG_DIR"          = "$HOME\.claudex\profiles\deepseek"
        "ANTHROPIC_BASE_URL"         = "https://api.deepseek.com/anthropic"
        "ANTHROPIC_AUTH_TOKEN"       = $DEEPSEEK_API_KEY
        "ANTHROPIC_API_KEY"          = ""
        "ANTHROPIC_MODEL"            = "deepseek-v4-pro"
        "ANTHROPIC_SMALL_FAST_MODEL" = "deepseek-v4-flash"
    }
}

function kimi-code {
    if (-not (Test-CcKey $KIMI_API_KEY "Kimi")) { return }
    $m = if ([string]::IsNullOrWhiteSpace($KIMI_MODEL)) { "kimi-k3" } else { $KIMI_MODEL }
    Set-CodeProvider -Label "Kimi" -EnvVars @{
        "CLAUDE_CONFIG_DIR"               = "$HOME\.claudex\profiles\kimi"
        "ANTHROPIC_BASE_URL"              = "https://api.moonshot.ai/anthropic"
        "ANTHROPIC_AUTH_TOKEN"            = $KIMI_API_KEY
        "ANTHROPIC_API_KEY"               = ""
        "ANTHROPIC_MODEL"                 = $m
        "ANTHROPIC_SMALL_FAST_MODEL"      = $m
        "ANTHROPIC_DEFAULT_OPUS_MODEL"    = $m
        "ANTHROPIC_DEFAULT_SONNET_MODEL"  = $m
        "ANTHROPIC_DEFAULT_HAIKU_MODEL"   = $m
        "ANTHROPIC_DEFAULT_FABLE_MODEL"   = $m
        "CLAUDE_CODE_SUBAGENT_MODEL"      = $m
        "ENABLE_TOOL_SEARCH"              = "false"
        "CLAUDE_CODE_AUTO_COMPACT_WINDOW" = "1048576"
    }
}

function gemini-code {
    if (-not (Test-CcKey $GEMINI_API_KEY "Gemini")) { return }
    if ([string]::IsNullOrWhiteSpace($CCR_GATEWAY_KEY)) {
        Write-Host "[hata] CCR_GATEWAY_KEY ayarli degil. Once 'gemini' komutunu bir kez calistir / kurulumu tamamla." -ForegroundColor Red
        return
    }
    if (-not (Ensure-CcrGateway)) { return }
    # Varsayilan Flash: Pro'nun GUNLUK istek limiti (RPD) dar - 250/gun
    # (bkz. gemini fonksiyonundaki not + docs/ccr-gemini.md §5).
    Set-CodeProvider -Label "Gemini" -EnvVars @{
        "CLAUDE_CONFIG_DIR"          = "$HOME\.claudex\profiles\gemini"
        "ANTHROPIC_BASE_URL"         = "http://127.0.0.1:3456"
        "ANTHROPIC_AUTH_TOKEN"       = $CCR_GATEWAY_KEY
        "ANTHROPIC_API_KEY"          = ""
        "ANTHROPIC_MODEL"            = "gemini,gemini-flash-latest"
        "ANTHROPIC_SMALL_FAST_MODEL" = "gemini,gemini-flash-lite-latest"
    }
}

# Ucu de ayni isi yapar (hangi saglayici kuruluysa onu kaldirir)
function deepseek-code-del { Remove-CodeProvider }
function kimi-code-del     { Remove-CodeProvider }
function gemini-code-del   { Remove-CodeProvider }
