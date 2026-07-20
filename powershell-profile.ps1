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
#  Kurulum (2026-07-21): provider + gateway anahtari headless olarak dogrudan
#  config.sqlite'a yazildi (UI gerekmez). KRITIK: config.sqlite'ta
#  profile.profiles[].enabled=false olmali; true kalirsa ccr, ~/.claude/
#  settings.json ve ~/.codex/config.toml'u ele gecirip ana claude komutunu
#  bozuyor (20-07'deki cokmenin sebebi buydu).
#  Detay: ~/.claude/bridges/ask-gemini.ps1 basindaki not.
function Ensure-CcrGateway {
    try {
        $null = Invoke-WebRequest -Uri "http://127.0.0.1:3456/" -UseBasicParsing -TimeoutSec 1 -ErrorAction Stop
    } catch {
        $env:CCR_WEB_AUTH_TOKEN = $CCR_WEB_AUTH_TOKEN
        Start-Process -WindowStyle Hidden -FilePath "ccr" -ArgumentList "start","--no-open"
        Start-Sleep -Seconds 2
    }
}

function gemini {
    if (-not (Test-CcKey $GEMINI_API_KEY "Gemini")) { return }
    if ([string]::IsNullOrWhiteSpace($CCR_GATEWAY_KEY)) {
        Write-Host "[hata] CCR_GATEWAY_KEY ayarli degil." -ForegroundColor Red
        Write-Host "       Once 'ccr ui' ile Gemini provider'i kur, Server sekmesindeki" -ForegroundColor Red
        Write-Host "       gateway anahtarini $CcKeyFile icindeki CCR_GATEWAY_KEY'e yaz." -ForegroundColor Red
        return
    }
    Ensure-CcrGateway
    Invoke-ClaudeProvider -ClaudeArgs $args -EnvVars @{
        CLAUDE_CONFIG_DIR          = "$HOME\.claudex\profiles\gemini"
        ANTHROPIC_BASE_URL         = "http://127.0.0.1:3456"
        ANTHROPIC_AUTH_TOKEN       = $CCR_GATEWAY_KEY
        ANTHROPIC_MODEL            = "gemini,gemini-pro-latest"
        ANTHROPIC_SMALL_FAST_MODEL = "gemini,gemini-flash-latest"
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
    Ensure-CcrGateway
    Set-CodeProvider -Label "Gemini" -EnvVars @{
        "CLAUDE_CONFIG_DIR"          = "$HOME\.claudex\profiles\gemini"
        "ANTHROPIC_BASE_URL"         = "http://127.0.0.1:3456"
        "ANTHROPIC_AUTH_TOKEN"       = $CCR_GATEWAY_KEY
        "ANTHROPIC_API_KEY"          = ""
        "ANTHROPIC_MODEL"            = "gemini,gemini-pro-latest"
        "ANTHROPIC_SMALL_FAST_MODEL" = "gemini,gemini-flash-latest"
    }
}

# Ucu de ayni isi yapar (hangi saglayici kuruluysa onu kaldirir)
function deepseek-code-del { Remove-CodeProvider }
function kimi-code-del     { Remove-CodeProvider }
function gemini-code-del   { Remove-CodeProvider }
