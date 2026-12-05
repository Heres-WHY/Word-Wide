param([string]$Flutter = '', [switch]$Offline, [switch]$Clean, [switch]$Web)
$ErrorActionPreference = 'Stop'
$flutterMutex = [System.Threading.Mutex]::new($false, 'Local\WordWideFlutterWork')
$ownsFlutterMutex = $false
try {
  try { $ownsFlutterMutex = $flutterMutex.WaitOne(0) }
  catch [System.Threading.AbandonedMutexException] { $ownsFlutterMutex = $true }
  if (-not $ownsFlutterMutex) { throw 'Word Wide Flutter work is busy. Wait for the active verify/build script; do not run native-asset tests and builds concurrently.' }
$project = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
if (-not $Flutter) {
  if ($env:FLUTTER_ROOT -and (Test-Path (Join-Path $env:FLUTTER_ROOT 'bin/flutter.bat'))) {
    $Flutter = Join-Path $env:FLUTTER_ROOT 'bin/flutter.bat'
  } else {
    $command = Get-Command flutter.bat -ErrorAction SilentlyContinue
    if (-not $command) { $command = Get-Command flutter -ErrorAction SilentlyContinue }
    if (-not $command) { throw 'Install Flutter and add it to PATH, or pass -Flutter <path-to-flutter.bat>.' }
    $Flutter = $command.Source
  }
}
$Flutter = (Get-Command $Flutter -ErrorAction Stop).Source
$drive = @('W:', 'V:', 'U:', 'T:') | Where-Object { -not (Test-Path ($_ + '\')) } | Select-Object -First 1
if (-not $drive) { throw 'No free temporary build drive (W, V, U, T).' }
& subst.exe $drive (Split-Path -Parent $project)
if ($LASTEXITCODE -ne 0) { throw 'Cannot map temporary build drive.' }
Push-Location ($drive + '\' + (Split-Path -Leaf $project))
try {
  if ($Clean) { & $Flutter clean; if ($LASTEXITCODE -ne 0) { throw 'Clean failed.' } }
  $getArgs = @('pub', 'get')
  if ($Offline) { $getArgs += '--offline' }
  & $Flutter @getArgs
  if ($LASTEXITCODE -ne 0) { throw 'Dependency installation failed. First-time builds require network access.' }
  & $Flutter build windows --release --no-pub
  if ($LASTEXITCODE -ne 0) { throw 'Windows build failed. Check flutter doctor -v and Visual Studio C++ desktop tools.' }
  Copy-Item -LiteralPath 'build/windows/x64/runner/Release/english_vocab.exe' -Destination 'build/windows/x64/runner/Release/Word Wide.exe' -Force
  if ($Web) {
    Write-Warning 'Web is retained for development; Windows is the competition acceptance platform.'
    & $Flutter build web --release --no-pub
    if ($LASTEXITCODE -ne 0) { throw 'Web build failed.' }
  }
  Write-Output 'Release ready: build/windows/x64/runner/Release/Word Wide.exe'
} finally {
  Pop-Location
  & subst.exe $drive /D
}

} finally {
  if ($ownsFlutterMutex) { $flutterMutex.ReleaseMutex() }
  $flutterMutex.Dispose()
}
