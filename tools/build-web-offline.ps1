param(
  [switch]$Emulator,
  [switch]$Staging,
  [switch]$ProductionAutoSync,
  [switch]$DisableAutoSync,
  [string]$Output = 'build/web'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

if ($Emulator -and $ProductionAutoSync) { throw 'Emulator and production auto-sync are mutually exclusive.' }
if ($Staging -and ($Emulator -or $ProductionAutoSync -or $DisableAutoSync -or
    ([IO.Path]::GetFullPath($Output).TrimEnd('\','/') -eq [IO.Path]::GetFullPath('build/web')))) {
  throw 'Staging requires a separate Web output directory and no other mode.'
}
if ($DisableAutoSync -and ($Emulator -or $ProductionAutoSync)) {
  throw 'DisableAutoSync cannot be combined with Emulator or ProductionAutoSync.'
}
if ($ProductionAutoSync -and $env:VLXD_PRODUCTION_BUILD_APPROVED -ne 'explicitly-reviewed') {
  throw 'Live auto-sync Web build must be started via tools/build-production-autosync.ps1.'
}
if ($Emulator -and ($Output -eq 'build/web')) {
  throw 'Emulator builds must use a separate output directory.'
}
if ((-not $Emulator) -and (-not $Staging) -and ($Output -ne 'build/web')) {
  Write-Warning "Production build uses live Firebase config; auto-sync enabled: $ProductionAutoSync."
}

$argsList = @(
  'build', 'web', '--release', '--no-pub',
  '--no-web-resources-cdn', '--pwa-strategy=none',
  "--output=$Output"
)
if ($Staging) {
  $stagingApp = '1:469576394939:web:433e77d83f47d1a522a19e'
  $result = & firebase.cmd apps:sdkconfig WEB $stagingApp --project vlxd-staging --non-interactive --json
  if ($LASTEXITCODE -ne 0) { throw 'Cannot load Firebase staging Web SDK config.' }
  $config = ($result | Out-String | ConvertFrom-Json).result.sdkConfig
  if ($config.projectId -ne 'vlxd-staging' -or $config.appId -ne $stagingApp -or -not $config.apiKey) {
    throw 'Unexpected Firebase staging Web SDK config.'
  }
  $argsList += '--dart-define=USE_FIREBASE_STAGING=true'
  $argsList += "--dart-define=STAGING_WEB_API_KEY=$($config.apiKey)"
  $argsList += '--dart-define=AUTO_SYNC_OUTBOX=false'
  $argsList += '--dart-define=ALLOW_PRODUCTION_AUTO_SYNC=false'
} elseif ($DisableAutoSync) {
  $argsList += '--dart-define=USE_FIREBASE_EMULATOR=false'
  $argsList += '--dart-define=AUTO_SYNC_OUTBOX=false'
  $argsList += '--dart-define=ALLOW_PRODUCTION_AUTO_SYNC=false'
} elseif ($Emulator) {
  $argsList += '--dart-define=USE_FIREBASE_EMULATOR=true'
  $argsList += '--dart-define=AUTO_SYNC_OUTBOX=true'
} elseif ($ProductionAutoSync) {
  # EXPLICIT opt-in. Called only by the guarded production builder.
  $argsList += '--dart-define=USE_FIREBASE_EMULATOR=false'
  $argsList += '--dart-define=AUTO_SYNC_OUTBOX=true'
  $argsList += '--dart-define=ALLOW_PRODUCTION_AUTO_SYNC=true'
} else {
  $argsList += '--dart-define=AUTO_SYNC_OUTBOX=false'
  $argsList += '--dart-define=ALLOW_PRODUCTION_AUTO_SYNC=false'
}

$argsList += "--dart-define=VLXD_PARTIAL_RETURN_REVIEWED=true"
& flutter @argsList
if ($LASTEXITCODE -ne 0) { throw 'Flutter web build failed.' }

$root = (Resolve-Path -LiteralPath $Output).Path
$resources = @(
  Get-ChildItem -LiteralPath $root -File -Recurse |
    ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\', '/') } |
    Where-Object { $_ -notmatch '^\.|\.symbols$|\.map$|^offline-(sw|manifest)\.js$' } |
    Sort-Object
)
foreach ($required in @('index.html', 'main.dart.js', 'sqlite3.wasm', 'drift_worker.js', 'flutter_bootstrap.js')) {
  if ($required -notin $resources) { throw "Missing web resource: $required" }
}
# Windows PowerShell 5.1-compatible SHA-256 and UTF-8 without BOM.
$fingerprint = ($resources | ForEach-Object {
  $fullPath = Join-Path $root ($_.Replace('/', [IO.Path]::DirectorySeparatorChar))
  "$_=$((Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash)"
}) -join "`n"
$sha = [System.Security.Cryptography.SHA256]::Create()
try {
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($fingerprint)
  $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '')
} finally { $sha.Dispose() }
$version = $hash.Substring(0, 24)
$manifest = @{ version = $version; files = $resources } | ConvertTo-Json -Compress -Depth 5
$outPath = Join-Path $root 'offline-manifest.js'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($outPath, "self.vlxdOfflineManifest = $manifest;", $utf8NoBom)
Write-Output "Web offline build complete: $version"
Write-Output "Output: $root"

