$ErrorActionPreference = "Continue"
$log = Join-Path $PWD "stickman-studio.log"
$shot = Join-Path $PWD "stickman-studio.png"

$proc = Start-Process python -ArgumentList "stickman-studio/main.py" -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
"started pid=$($proc.Id)"

# Wait for a visible main window (up to 90 seconds)
$deadline = (Get-Date).AddSeconds(90)
$title = ""
while ((Get-Date) -lt $deadline) {
  Start-Sleep -Seconds 3
  $proc.Refresh()
  if ($proc.HasExited) { "process exited early code=$($proc.ExitCode)"; break }
  $title = $proc.MainWindowTitle
  if ($title) { "window title=$title"; break }
}
Start-Sleep -Seconds 8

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
