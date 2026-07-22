# Gemini API anahtarini degistirir: dogrular -> .keys.ps1'e yazar -> CCR'i
# yeniden seed eder -> servisi yeniden baslatir -> uctan uca test eder.
#
# Anahtar hicbir zaman koda/repoya yazilmaz; yalnizca ~/.claudex/.keys.ps1'de durur.
#
# Kullanim (BASTAKI "&" SART - onsuz PowerShell yolu sadece metin sanir):
#
#   ONERILEN - anahtar ekranda gorunmez, PSReadLine gecmisine dusmez:
#     & .\scripts\rotate-gemini-key.ps1
#     (script anahtari gizli sorar)
#
#   Panodan:
#     & .\scripts\rotate-gemini-key.ps1 -FromClipboard
#
#   Dogrudan (KACIN - PowerShell gecmis dosyasina duz metin duser):
#     & .\scripts\rotate-gemini-key.ps1 -NewKey "AIza..."
#
# Once https://aistudio.google.com/apikey adresinden ESKI anahtari SIL,
# yeni anahtar olustur, sonra bu script'i calistir.

[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$NewKey,
    [switch]$FromClipboard
)

if ($FromClipboard) {
    $NewKey = (Get-Clipboard | Out-String).Trim()
    if ([string]::IsNullOrWhiteSpace($NewKey)) {
        Write-Host "[hata] Pano bos." -ForegroundColor Red; exit 1
    }
}

if ([string]::IsNullOrWhiteSpace($NewKey)) {
    # -AsSecureString: yazarken ekranda gorunmez, PSReadLine gecmisine dusmez.
    $sec = Read-Host "Yeni Gemini API anahtari (gorunmez)" -AsSecureString
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try   { $NewKey = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr) }
    finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

$NewKey = $NewKey.Trim()
if ([string]::IsNullOrWhiteSpace($NewKey)) {
    Write-Host "[hata] Anahtar bos." -ForegroundColor Red; exit 1
}

$ErrorActionPreference = 'Stop'
$KeyFile   = Join-Path $HOME ".claudex\.keys.ps1"
$ScriptDir = $PSScriptRoot            # ccr-seed.js / ccr-virtual-profiles.js burada
$Ccr       = "ccr.cmd"

function Say($m, $c = 'Gray') { Write-Host $m -ForegroundColor $c }

if (-not (Test-Path $KeyFile)) {
    Say "[hata] Anahtar dosyasi yok: $KeyFile" Red
    Say "       Once olustur (bkz. README - Manuel Kurulum)." Yellow
    exit 1
}

# -- 1. Yeni anahtari DOGRULA (yazmadan once) --------------------------------
Say "[1/5] Yeni anahtar dogrulaniyor..." Cyan
$base = "https://generativelanguage.googleapis.com/v1beta"
try {
    $null = Invoke-RestMethod -Uri "$base/models?key=$NewKey" -TimeoutSec 20 -ErrorAction Stop
} catch {
    Say "  HATA: anahtar kimlik dogrulamasindan gecmedi (models.list basarisiz)." Red
    Say "  $($_.Exception.Message)" Red
    Say "  .keys.ps1 DEGISTIRILMEDI." Yellow
    exit 1
}

# Gercek uretim cagrisi: kota/faturalandirma da calisiyor mu?
$body = @{ contents = @(@{ parts = @(@{ text = "say OK" }) }) } | ConvertTo-Json -Depth 6
try {
    $null = Invoke-RestMethod -Uri "$base/models/gemini-flash-latest:generateContent?key=$NewKey" `
        -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 60 -ErrorAction Stop
    Say "  OK - anahtar gecerli ve uretim cagrisi calisiyor." Green
} catch {
    Say "  HATA: generateContent basarisiz (anahtar gecerli olabilir ama kota/faturalandirma sorunu)." Red
    Say "  $($_.Exception.Message)" Red
    Say "  .keys.ps1 DEGISTIRILMEDI." Yellow
    exit 1
}

# -- 2. .keys.ps1'i yedekle ve guncelle --------------------------------------
Say "[2/5] .keys.ps1 guncelleniyor..." Cyan
$backup = Join-Path $HOME ".claude\backups\keys-$(Get-Date -Format 'yyyyMMdd-HHmmss').ps1"
$null = New-Item -ItemType Directory -Force -Path (Split-Path $backup)
Copy-Item $KeyFile $backup -Force
Say "  yedek: $backup"

$text = [System.IO.File]::ReadAllText($KeyFile)
$pattern = '(?m)^\$GEMINI_API_KEY\s*=\s*".*"$'
if ($text -notmatch $pattern) {
    Say "  HATA: .keys.ps1 icinde `$GEMINI_API_KEY satiri bulunamadi. Elle duzenle." Red
    exit 1
}
$text = [regex]::Replace($text, $pattern, ('$GEMINI_API_KEY = "' + $NewKey + '"'))
[System.IO.File]::WriteAllText($KeyFile, $text, (New-Object System.Text.UTF8Encoding($false)))
Say "  OK" Green

# -- 3. CCR'i yeni anahtarla yeniden seed et ---------------------------------
Say "[3/5] CCR yeniden seed ediliyor..." Cyan
. $KeyFile
& $Ccr stop *> $null
Start-Sleep -Seconds 2

$env:GEMINI_API_KEY  = $GEMINI_API_KEY
$env:CCR_GATEWAY_KEY = $CCR_GATEWAY_KEY
node (Join-Path $ScriptDir "ccr-seed.js")
if ($LASTEXITCODE -ne 0) { Say "  HATA: seed basarisiz." Red; exit 1 }
node (Join-Path $ScriptDir "ccr-virtual-profiles.js")
if ($LASTEXITCODE -ne 0) { Say "  HATA: sanal profiller yazilamadi." Red; exit 1 }

# -- 4. Servisi baslat ve sagligi bekle --------------------------------------
Say "[4/5] CCR baslatiliyor..." Cyan
$env:CCR_WEB_AUTH_TOKEN = $CCR_WEB_AUTH_TOKEN
# NOT: "ccr" degil "ccr.cmd" - PS komut cozumlemesinde ccr.ps1 once gelir ve
# Start-Process .ps1'i calistirmak yerine editorde ACAR.
Start-Process -WindowStyle Hidden -FilePath $Ccr -ArgumentList "start", "--no-open"

$healthy = $false
foreach ($i in 1..25) {
    Start-Sleep -Seconds 1
    try {
        $null = Invoke-WebRequest -Uri "http://127.0.0.1:3456/" -UseBasicParsing -TimeoutSec 2 -ErrorAction Stop
        if ((Invoke-RestMethod -Uri "http://127.0.0.1:3457/health" -TimeoutSec 3 -ErrorAction Stop).status -eq 'ok') {
            $healthy = $true; break
        }
    } catch { }
}
if (-not $healthy) { Say "  HATA: gateway ayaga kalkmadi. 'ccr-fix' dene." Red; exit 1 }
Say "  OK - router (3456) + gateway (3457) ayakta." Green

# -- 5. Uctan uca test -------------------------------------------------------
Say "[5/5] Uctan uca test..." Cyan
$msg = @{
    model      = "claude-haiku-4-5"
    max_tokens = 1024
    messages   = @(@{ role = "user"; content = "Reply with exactly: ROTATED" })
} | ConvertTo-Json -Depth 6

try {
    $r = Invoke-RestMethod -Uri "http://127.0.0.1:3456/v1/messages" -Method Post `
        -ContentType 'application/json' -TimeoutSec 90 `
        -Headers @{ "x-api-key" = $CCR_GATEWAY_KEY; "anthropic-version" = "2023-06-01" } `
        -Body $msg -ErrorAction Stop
    Say "  OK - yanit: '$($r.content[0].text)'  (model: $($r.model))" Green
} catch {
    Say "  HATA: gecit uzerinden istek basarisiz." Red
    Say "  $($_.Exception.Message)" Red
    exit 1
}

Write-Host ""
Say "ANAHTAR DEGISTIRILDI. Acik 'gemini' terminallerini kapatip yeniden ac." Green
Say "Eski anahtari AI Studio'dan sildigini dogrula: https://aistudio.google.com/apikey" Yellow
