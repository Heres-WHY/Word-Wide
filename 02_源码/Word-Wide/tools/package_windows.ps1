param([string]$OutputName = 'Word-Wide-Windows')
$ErrorActionPreference = 'Stop'
if ($OutputName -notmatch '^[A-Za-z0-9._-]+$') { throw 'OutputName must contain only letters, numbers, dots, underscores or hyphens.' }
$project = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$release = Join-Path $project 'build/windows/x64/runner/Release'
$dist = Join-Path $project 'dist'
$stage = Join-Path $dist $OutputName
$zip = "$stage.zip"
if (-not (Test-Path (Join-Path $release 'Word Wide.exe'))) { throw 'Build Windows release first.' }
if ((Test-Path $stage) -or (Test-Path $zip)) { throw 'Output already exists. Use a new -OutputName; existing packages are not overwritten.' }
# Inspect the build output before copying. Never package personal profiles or font files.
$badFiles = Get-ChildItem -LiteralPath $release -Recurse -File | Where-Object {
  $_.Extension -in @('.db', '.sqlite', '.sqlite3', '.ttf', '.ttc', '.otf', '.gguf', '.safetensors', '.dpapi', '.pending') -and $_.Name -ne 'MaterialIcons-Regular.otf'
}
$badDirs = Get-ChildItem -LiteralPath $release -Recurse -Directory | Where-Object { $_.Name -in @('userdata', 'backups', 'credentials') }
if ($badFiles -or $badDirs) { throw 'Release output contains personal databases, non-SDK font files, or model weights. Rebuild from clean source.' }
New-Item -ItemType Directory -Path $stage -Force | Out-Null
Get-ChildItem -LiteralPath $release | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $stage -Recurse }
Copy-Item -LiteralPath (Join-Path $project 'README.md') -Destination $stage
Copy-Item -LiteralPath (Join-Path $project 'THIRD_PARTY_NOTICES.md') -Destination $stage
foreach ($folder in @('third_party','docs','examples')) {
  Copy-Item -LiteralPath (Join-Path $project $folder) -Destination $stage -Recurse
}
# NOTICE includes full original resource licenses as well as the package inventory.
$resource = Join-Path $stage 'third_party/resource-licenses'
New-Item -ItemType Directory -Path $resource -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $project 'assets/wordbooks/LICENSES.txt') -Destination (Join-Path $resource 'wordbooks-LICENSES.txt')
Copy-Item -LiteralPath (Join-Path $project 'assets/dictionary/LICENSE.txt') -Destination (Join-Path $resource 'ECDICT-LICENSE.txt')
Copy-Item -LiteralPath (Join-Path $project 'assets/dictionary/SOURCE.md') -Destination (Join-Path $resource 'ECDICT-SOURCE.md')
Compress-Archive -LiteralPath $stage -DestinationPath $zip
Write-Output "Package ready: $zip"
