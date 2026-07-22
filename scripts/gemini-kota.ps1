# Hangi Gemini modeli SU AN gercekten calisiyor? Dogrudan Google'a sorar
# (CCR bypass edilir), yani 429 gelirse suclu CCR degil kotadir.
#
# Kullanim (bastaki "&" sart, onsuz PowerShell yolu sadece metin sanir):
#   & .\scripts\gemini-kota.ps1
# ya da profildeki kisayol:  gemini-kota
#
# Anahtar SADECE ~/.claudex/.keys.ps1 veya GEMINI_API_KEY ortam degiskeninden
# okunur — koda gomulmez.

[CmdletBinding()]
param()

$KeyFile = Join-Path $HOME ".claudex\.keys.ps1"
if (Test-Path $KeyFile) { . $KeyFile }
if ([string]::IsNullOrWhiteSpace($GEMINI_API_KEY)) { $GEMINI_API_KEY = $env:GEMINI_API_KEY }
if ([string]::IsNullOrWhiteSpace($GEMINI_API_KEY)) {
    Write-Host "[hata] GEMINI_API_KEY bos ($KeyFile veya ortam degiskeni)." -ForegroundColor Red; exit 1
}

$base = "https://generativelanguage.googleapis.com/v1beta/models"
$body = @{ contents = @(@{ parts = @(@{ text = "say OK" }) }) } | ConvertTo-Json -Depth 6

$models = @(
    @{ n = 'gemini-pro-latest';        rol = 'opus / fable  (Pro)' },
    @{ n = 'gemini-flash-latest';      rol = 'sonnet        (Flash)' },
    @{ n = 'gemini-flash-lite-latest'; rol = 'haiku         (Flash Lite)' }
)

Write-Host ""
Write-Host "  Gemini kota durumu (dogrudan Google'a soruldu)" -ForegroundColor Cyan
Write-Host "  ---------------------------------------------"

$proOk = $false
foreach ($m in $models) {
    $name = $m.n
    try {
        $r = Invoke-RestMethod -Uri "$base/$name`:generateContent?key=$GEMINI_API_KEY" `
            -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 90 -ErrorAction Stop
        $ver = $r.modelVersion
        Write-Host ("  [OK]   {0,-26} {1,-22} -> {2}" -f $name, $m.rol, $ver) -ForegroundColor Green
        if ($name -eq 'gemini-pro-latest') { $proOk = $true }
    } catch {
        $code = $null
        if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
        $label = if ($code -eq 429) { "KOTA YOK (429)" } else { "HATA ($code)" }
        Write-Host ("  [--]   {0,-26} {1,-22} -> {2}" -f $name, $m.rol, $label) -ForegroundColor Red
    }
    Start-Sleep -Seconds 2
}

Write-Host ""
if (-not $proOk) {
    Write-Host "  Pro kapali. Bu CCR arizasi DEGIL - Google tarafindaki kota." -ForegroundColor Yellow
    Write-Host "  EN OLASI SEBEP: Pro'nun GUNLUK istek limiti (RPD) dolmus." -ForegroundColor Yellow
    Write-Host "    Tier 1'de Gemini 3.1 Pro = 250 istek/gun. Flash = 10.000/gun." -ForegroundColor Yellow
    Write-Host "    RPD dolunca istek BOYUTUNDAN BAGIMSIZ olarak her cagri 429 doner."
    Write-Host "    RPD gece yarisi (Pasifik saati) sifirlanir - yarin tekrar calisir."
    Write-Host "  Kontrol: https://aistudio.google.com/rate-limit -> Gemini 3 Pro satiri"
    Write-Host "           RPD cubugu kirmizi/dolu ise teshis budur."
    Write-Host "  Kalici cozum: Tier 2 (100 USD HARCAMA + ilk odemeden 3 gun sonra, otomatik)."
    Write-Host "                Bakiye/kredi yuklemek tier YUKSELTMEZ - sayac harcamaya bakar."
    Write-Host "  Bu arada opus/fable disindaki her sey calisiyor: /model sonnet veya /model haiku"
    Write-Host "  Fallback zinciri acikken opus istegi de otomatik Flash'a duser (429 ile olmez)."
} else {
    Write-Host "  Pro ACIK. Varsayilani Pro yapmak istersen:" -ForegroundColor Green
    Write-Host "    PowerShell profilinde gemini fonksiyonu ->"
    Write-Host "    ANTHROPIC_MODEL = 'gemini,gemini-pro-latest'"
    Write-Host "  veya gemini terminalinde: /model opus"
}
Write-Host ""
