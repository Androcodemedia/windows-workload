$ErrorActionPreference = "Stop"
$root = $PWD.Path
$app = Join-Path $root "stickman-studio"
$appData = Join-Path $root "stickman-appdata"
$models = Join-Path $root "stickman-models"
$output = Join-Path $root "render-output"
$artifact = Join-Path $root "render-artifact"
New-Item -ItemType Directory -Force $appData, $models, $output, $artifact | Out-Null

$settings = @{
  first_launch_completed = $true
  hardware_auto_configured = $true
  output_dir = $output
  default_voice = "am_michael"
  default_format = "9:16"
  default_resolution = "720p"
  default_fps = 24
  check_updates_on_startup = $false
} | ConvertTo-Json
Set-Content -Path (Join-Path $appData "settings.json") -Value $settings -Encoding utf8
$env:STICKMAN_APPDATA_DIR = $appData
$env:STICKMAN_MODELS_DIR = $models
$env:QT_QPA_PLATFORM = "offscreen"
$env:PYTHONUTF8 = "1"

function Get-ModelFile($Url, $Dest, $Sha256) {
  New-Item -ItemType Directory -Force (Split-Path $Dest) | Out-Null
  if (Test-Path $Dest) {
    $hash = (Get-FileHash $Dest -Algorithm SHA256).Hash
    if ($hash -eq $Sha256) { "model cached: $Dest ($((Get-Item $Dest).Length) bytes)"; return }
    Remove-Item $Dest -Force
  }
  $sw = [Diagnostics.Stopwatch]::StartNew()
  Invoke-WebRequest -Uri $Url -OutFile $Dest
  $hash = (Get-FileHash $Dest -Algorithm SHA256).Hash
  if ($hash -ne $Sha256) { throw "SHA256 mismatch for $Dest" }
  "model downloaded: $Dest ($((Get-Item $Dest).Length) bytes, $([math]::Round($sw.Elapsed.TotalSeconds,1))s)"
}

Get-ModelFile "https://huggingface.co/OllmOne/Kokoro-82M-v1.0-ONNX/resolve/main/kokoro-v1.0.int8.onnx" (Join-Path $models "kokoro\kokoro-v1.0.int8.onnx") "6E742170D309016E5891A994E1CE1559C702A2CCD0075E67EF7157974F6406CB"
Get-ModelFile "https://huggingface.co/fastrtc/kokoro-onnx/resolve/main/voices-v1.0.bin" (Join-Path $models "kokoro\voices-v1.0.bin") "BCA610B8308E8D99F32E6FE4197E7EC01679264EFED0CAC9140FE9C29F1FBF7D"
Get-ModelFile "https://huggingface.co/Xenova/all-MiniLM-L6-v2/resolve/main/onnx/model_quantized.onnx" (Join-Path $models "semantic\model_quantized.onnx") "AFDB6F1A0E45B715D0BB9B11772F032C399BABD23BFC31FED1C170AFC848BDB1"
Get-ModelFile "https://huggingface.co/Xenova/all-MiniLM-L6-v2/resolve/main/tokenizer.json" (Join-Path $models "semantic\tokenizer.json") "DA0E79933B9ED51798A3AE27893D3C5FA4A201126CEF75586296DF9B4D2C62A0"

$queue = Join-Path $root "render-queue.json"
Copy-Item (Join-Path $root "scripts\stickman-render-queue.json") $queue -Force
$log = Join-Path $artifact "stickman-render.log"
$sw = [Diagnostics.Stopwatch]::StartNew()
& python (Join-Path $app "main.py") --batch $queue 2>&1 | Tee-Object -FilePath $log
$code = $LASTEXITCODE
"render_exit=$code render_seconds=$([math]::Round($sw.Elapsed.TotalSeconds,1))" | Tee-Object -FilePath $log -Append
Copy-Item $queue (Join-Path $artifact "render-queue-result.json") -Force -ErrorAction SilentlyContinue
Get-ChildItem $output -File -ErrorAction SilentlyContinue | ForEach-Object {
  Copy-Item $_.FullName (Join-Path $artifact $_.Name) -Force
  "output: $($_.Name) ($($_.Length) bytes)"
}
$mp4 = Get-ChildItem $artifact -Filter *.mp4 -File -ErrorAction SilentlyContinue | Select-Object -First 1
if ($mp4) {
  & ffprobe -v error -show_entries format=duration,size,bit_rate -show_entries stream=codec_type,codec_name,width,height,r_frame_rate,sample_rate,channels -of json $mp4.FullName | Tee-Object -FilePath (Join-Path $artifact "ffprobe.json")
}
if ($code -ne 0) { exit $code }
if (-not $mp4) { throw "Render finished without an MP4 output" }
