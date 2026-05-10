$ErrorActionPreference = "Stop"

# ---------------- CONFIG ----------------
$InstallerPage = "https://www.gonitro.com/installers/nls/v14/msi/download"
$TempDir       = "$env:ProgramData\NitroIntune"
$MsiPath       = "$TempDir\nitro_nls_latest.msi"
$LogPath       = "$TempDir\Nitro-NLS-Update.log"

# ---------------- LOGGING ----------------
if (!(Test-Path $TempDir)) {
    New-Item -Path $TempDir -ItemType Directory -Force | Out-Null
}

function Log {
    param ([string]$Message)
    Add-Content -Path $LogPath -Value "$(Get-Date -Format s)  $Message"
}

# ---------------- VERSION DETECTION ----------------
function Get-InstalledNitroVersion {
    $paths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )

    foreach ($path in $paths) {
        Get-ItemProperty $path -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like "Nitro Pro*" -or $_.DisplayName -like "Nitro PDF Pro*" } |
        ForEach-Object {
            try { return [version]$_.DisplayVersion } catch {}
        }
    }
    return $null
}

# ---------------- MAIN ----------------
Log "Starting Nitro NLS dynamic update job"

$InstalledVersion = Get-InstalledNitroVersion
if ($InstalledVersion) {
    Log "Installed Nitro version: $InstalledVersion"
} else {
    Log "Nitro not currently installed"
}

# Download installer page
$html = Invoke-WebRequest -Uri $InstallerPage -UseBasicParsing

# Extract latest NLS MSI URL (Nitro consistently hosts under downloads.gonitro.com)
$LatestMsiUrl = ($html.Links |
    Where-Object { $_.href -match "downloads\.gonitro\.com/.+nitro_pro\d+_nls_x64\.msi" } |
    Select-Object -First 1).href

if (-not $LatestMsiUrl) {
    throw "Failed to locate latest Nitro NLS MSI URL."
}

Log "Resolved latest MSI URL: $LatestMsiUrl"

# Download MSI
Invoke-WebRequest -Uri $LatestMsiUrl -OutFile $MsiPath -UseBasicParsing

# Extract version from MSI
$windowsInstaller = New-Object -ComObject WindowsInstaller.Installer
$db = $windowsInstaller.OpenDatabase($MsiPath, 0)
$q = $db.OpenView("SELECT Value FROM Property WHERE Property='ProductVersion'")
$q.Execute()
$LatestVersion = [version]($q.Fetch().StringData(1))

Log "Latest MSI version: $LatestVersion"

# Compare versions
if ($InstalledVersion -and $InstalledVersion -ge $LatestVersion) {
    Log "Installed version is current or newer. No action needed."
    exit 0
}

Log "Upgrading Nitro to $LatestVersion"

$proc = Start-Process msiexec.exe -ArgumentList "/i `"$MsiPath`" /qn /norestart" -Wait -PassThru
Log "MSI exit code: $($proc.ExitCode)"

if ($proc.ExitCode -ne 0) {
    throw "Nitro MSI install failed with exit code $($proc.ExitCode)"
}

Log "Nitro NLS update completed successfully"
exit 0