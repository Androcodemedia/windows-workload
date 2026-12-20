$ErrorActionPreference = "Continue"
$log = Join-Path $PWD "stickman-studio.log"
$shot = Join-Path $PWD "stickman-studio.png"

# Pre-seed settings so the first-launch setup dialog never appears, and
# size the main window to fit the 1024x768 runner desktop.
$appData = Join-Path $PWD "stickman-appdata"
New-Item -ItemType Directory -Force $appData | Out-Null
$settings = @{
  first_launch_completed = $true
  hardware_auto_configured = $true
  window_x = 5
  window_y = 5
  window_width = 1010
  window_height = 700
} | ConvertTo-Json
Set-Content -Path (Join-Path $appData "settings.json") -Value $settings -Encoding utf8
$env:STICKMAN_APPDATA_DIR = $appData

# Minimize other windows so the app window is not covered.
try { (New-Object -ComObject Shell.Application).MinimizeAll() } catch { "minimize-all failed: $_" }
Start-Sleep -Seconds 1

$proc = Start-Process python -ArgumentList "stickman-studio/main.py" -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
"started pid=$($proc.Id)"

# Wait for the main window (up to 120 seconds), skipping splash/setup titles.
$deadline = (Get-Date).AddSeconds(120)
$title = ""
while ((Get-Date) -lt $deadline) {
  Start-Sleep -Seconds 3
  $proc.Refresh()
  if ($proc.HasExited) { "process exited early code=$($proc.ExitCode)"; break }
  $title = $proc.MainWindowTitle
  if ($title -and $title -notmatch "Welcome|splash") { "window title=$title"; break }
}
Start-Sleep -Seconds 10

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Cursor]::Position = New-Object System.Drawing.Point(5, 5)
Start-Sleep -Seconds 2
$bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$bmp = New-Object System.Drawing.Bitmap($bounds.Width, $bounds.Height)
$gfx = [System.Drawing.Graphics]::FromImage($bmp)
$gfx.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
$bmp.Save($shot, [System.Drawing.Imaging.ImageFormat]::Png)
"screenshot=$($bounds.Width)x$($bounds.Height) title=$title"

if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
Get-Content $log -ErrorAction SilentlyContinue | Select-Object -Last 40
Get-Content "$log.err" -ErrorAction SilentlyContinue | Select-Object -Last 40
if (-not (Test-Path $shot)) { exit 1 }
if (-not $title -or $title -match "Welcome") { "main window not reached"; exit 1 }
