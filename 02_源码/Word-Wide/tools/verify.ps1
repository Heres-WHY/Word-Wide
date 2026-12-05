param(
  [ValidateSet('all','reader','data','learning','appearance','navigation','ai','examples','release')][string]$Area='all',
  [string]$Flutter='', [switch]$Build, [switch]$CheckOnly, [switch]$DryRun, [switch]$Public
)
$ErrorActionPreference='Stop'
$project=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$guardArgs=@((Join-Path $PSScriptRoot 'project_guard.py'))
if ($Public) { $guardArgs+='--public' }
& python @guardArgs
if ($LASTEXITCODE -ne 0) { throw 'Project guard failed; inspect the specific contract before running Flutter.' }
if ($CheckOnly) { return }
$tests=@()
switch ($Area) {
 'reader' { $tests=@('reference_dictionary_test.dart','articles_ui_test.dart','competition_reading_ui_test.dart','word_meaning_priority_test.dart','selection_actions_test.dart','article_comments_test.dart','article_editing_regression_test.dart','article_selection_test.dart','article_workflow_ui_test.dart','reader_comfort_test.dart','reader_selection_regression_test.dart','reader_panel_polish_test.dart') }
 'data' { $tests=@('word_editor_regression_test.dart','article_migration_test.dart','folders_usage_links_test.dart','backup_test.dart','word_management_test.dart','note_flow_test.dart','word_detail_notes_test.dart') }
 'learning' { $tests=@('study_atomicity_test.dart','learning_service_test.dart','srs_test.dart','completion_regression_test.dart','daily_task_test.dart','review_projection_test.dart','stats_service_test.dart','upgrade_features_test.dart') }
 'appearance' { $tests=@('search_theme_regression_test.dart','word_editor_regression_test.dart','word_ui_unification_test.dart','font_theme_ui_test.dart','global_upgrade_ui_test.dart','secondary_pages_test.dart','reader_comfort_test.dart') }
 'navigation' { $tests=@('search_theme_regression_test.dart','instant_navigation_test.dart','workspace_navigation_test.dart','activity_entry_points_test.dart','flat_catalog_ui_test.dart','secondary_pages_test.dart') }
 'ai' { $tests=@('ai_pronunciation_test.dart','word_definition_search_test.dart','reading_depth_test.dart','ai_api_test.dart','ollama_context_test.dart','ollama_management_test.dart','reading_vocabulary_test.dart','reader_controls_ui_test.dart') }
 'examples' { $tests=@('example_collection_test.dart','selection_actions_test.dart','article_selection_test.dart','reader_controls_ui_test.dart','ai_api_test.dart','word_management_test.dart','word_detail_notes_test.dart','backup_test.dart') }
 'release' { $Build=$true }
}
foreach ($test in $tests) { if (-not (Test-Path (Join-Path $project ('test/'+$test)))) { throw "Missing mapped test: $test" } }
if ($Area -eq 'release' -and -not (Test-Path (Join-Path $project 'test/study_atomicity_test.dart'))) { throw 'Release acceptance regression is missing.' }
$testArgs=@('test','--no-pub','--concurrency=4')
foreach ($test in $tests) { $testArgs+=('test/'+$test) }
if ($DryRun) {
 Write-Output ('Planned Flutter command: flutter '+($testArgs -join ' '))
 if ($Area -eq 'release') { Write-Output 'Atomicity release acceptance is included in test/study_atomicity_test.dart in the normal suite.' }
 if ($Build) { Write-Output 'Then: tools/build_windows.ps1 (same serialized invocation)' }
 return
}
$flutterMutex=[System.Threading.Mutex]::new($false,'Local\WordWideFlutterWork')
$ownsFlutterMutex=$false
try {
 try { $ownsFlutterMutex=$flutterMutex.WaitOne(0) }
 catch [System.Threading.AbandonedMutexException] { $ownsFlutterMutex=$true }
 if (-not $ownsFlutterMutex) { throw 'Word Wide Flutter work is busy. Wait for the active verify/build script.' }
 if (-not $Flutter) {
  if ($env:FLUTTER_ROOT) { $Flutter=Join-Path $env:FLUTTER_ROOT 'bin/flutter.bat' }
  else {
   $command=Get-Command flutter.bat -ErrorAction SilentlyContinue
   if (-not $command) { $command=Get-Command flutter -ErrorAction SilentlyContinue }
   if (-not $command) { throw 'Set Flutter on PATH, FLUTTER_ROOT, or pass -Flutter.' }
   $Flutter=$command.Source
  }
 }
 $Flutter=(Get-Command $Flutter -ErrorAction Stop).Source
 Push-Location $project
 try {
  & $Flutter pub get
  if ($LASTEXITCODE -ne 0) { throw 'Dependency installation failed.' }
  & $Flutter @testArgs
  if ($LASTEXITCODE -ne 0) { throw 'Flutter tests failed.' }
  if ($Build) { & (Join-Path $PSScriptRoot 'build_windows.ps1') -Flutter $Flutter }
 } finally { Pop-Location }
} finally {
 if ($ownsFlutterMutex) { $flutterMutex.ReleaseMutex() }
 $flutterMutex.Dispose()
}
