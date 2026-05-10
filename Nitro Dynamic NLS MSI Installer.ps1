# Nitro PDF Pro 14 (MSI) - Dynamic download + install (Datto RMM)

$ErrorActionPreference = "Stop"

# Nitro "latest MSI" landing page (NLS v14 MSI)
$downloadPageUrl = "https://www.gonitro.com/installers/nls/v14/msi/download"

$pkgDir  = Join-Path $env:ProgramData "CentraStage\Packages\Nitro"
$logDir  = Join-Path $env:ProgramData "CentraStage\Logs"
$null = New-Item -Path $pkgDir -ItemType Directory -Force
$null = New-Item -Path $logDir -ItemType Directory -Force

$logFile = Join-Path $logDir "NitroPro_dynamic_install_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
$msiPath = Join-Path $pkgDir  "nitro_pro14_nls_x64_latest.msi"

function Write-Log {
    param([string]$Message)
    $line = "[{0}] {1}" -f (Get-Date -Format "s"), $Message
    $line | Tee-Object -FilePath $logFile -Append
}

Write-Log "Starting Nitro MSI dynamic install."
Write-Log "Download page: $downloadPageUrl"
Write-Log "Target MSI: $msiPath"

# Ensure modern TLS
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
} catch {}

# Download the HTML page
Write-Log "Fetching download page HTML..."
$html = (Invoke-WebRequest -Uri $downloadPageUrl -UseBasicParsing).Content

# Extract an MSI link from the page (best-effort).
# Looks for any URL that ends with .msi
$msiUrl = [regex]::Match($html, 'https?://[^\s"''<>]+\.msi', 'IgnoreCase').Value

if (-not $msiUrl) {
    throw "Could not locate an MSI URL in the download page HTML."
}

Write-Log "Discovered MSI URL: $msiUrl"

# Download MSI (retry a few times)
$retries = 3
for ($i=1; $i -le $retries; $i++) {
    try {
        Write-Log "Downloading MSI (attempt $i/$retries)..."
        Invoke-WebRequest -Uri $msiUrl -OutFile $msiPath -UseBasicParsing
        break
    } catch {
        Write-Log "Download attempt failed: $($_.Exception.Message)"
        if ($i -eq $retries) { throw }
        Start-Sleep -Seconds (3 * $i)
    }
}

if (-not (Test-Path $msiPath)) {
    throw "MSI download failed; file not found at $msiPath"
}

Unblock-File -Path $msiPath -ErrorAction SilentlyContinue

Write-Log "Installing MSI via msiexec..."
$arguments = @(
    "/i `"$msiPath`""
    "/qn"
    "/norestart"
    "/L*v `"$logFile`""
)

$proc = Start-Process -FilePath "msiexec.exe" -ArgumentList ($arguments -join ' ') -Wait -PassThru

switch ($proc.ExitCode) {
    0    { Write-Log "Install succeeded (0)."; exit 0 }
    3010 { Write-Log "Install succeeded; reboot required (3010)."; exit 0 }
    default {
        Write-Log "Install failed with exit code $($proc.ExitCode)."
        exit $proc.ExitCode
    }
}
