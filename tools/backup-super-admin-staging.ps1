param(
  [Parameter(Mandatory)][string]$BackupDirectory,
  [string]$Gcloud = (Join-Path $env:LOCALAPPDATA 'Google/Cloud SDK/google-cloud-sdk/bin/gcloud.cmd')
)

$ErrorActionPreference = 'Stop'
$backupRoot = (Get-Item -LiteralPath $BackupDirectory -ErrorAction Stop).FullName
if (!(Test-Path -LiteralPath $backupRoot -PathType Container)) { throw 'Cần thư mục sao lưu có sẵn.' }
$workspace = (Get-Item -LiteralPath (Split-Path -Parent $PSScriptRoot)).FullName
$comparison = [StringComparison]::OrdinalIgnoreCase
if ($backupRoot.Equals($workspace, $comparison) -or $backupRoot.StartsWith($workspace + [IO.Path]::DirectorySeparatorChar, $comparison)) {
  throw 'Chọn thư mục sao lưu bên ngoài gói và mã nguồn.'
}

$id = 'vlxd-staging-' + [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
$pending = Join-Path $backupRoot ".$id.pending"
$result = Join-Path $backupRoot $id
if ((Test-Path -LiteralPath $pending) -or (Test-Path -LiteralPath $result)) { throw 'Tên bộ sao lưu đã tồn tại.' }
New-Item -ItemType Directory -Path $pending | Out-Null
$backupTool = Join-Path $PSScriptRoot 'restore-super-admin-staging.ps1'
$entries = foreach ($store in 'bay-hai', 'hai-soc') {
  $file = Join-Path $pending "$store.json"
  & $backupTool -Store $store -ExportBackup $file -Gcloud $Gcloud | Out-Null
  $verified = & $backupTool -VerifyBackup $file | ConvertFrom-Json -ErrorAction Stop
  if ($verified.status -ne 'verified' -or @($verified.stores).Count -ne 1 -or $verified.stores[0] -ne $store) {
    throw 'Định danh cửa hàng trong bản sao không khớp.'
  }
  [ordered]@{ store = $store; file = "$store.json"; backupId = $verified.id; capturedAt = $verified.at;
    snapshotSha256 = $verified.sha256; fileSha256 = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() }
}
$manifest = [ordered]@{ format = 'vlxd-staging-backup-set-1'; project = 'vlxd-staging'; stores = @($entries) }
[IO.File]::WriteAllText((Join-Path $pending 'MANIFEST.json'), ($manifest | ConvertTo-Json -Depth 6))
[IO.Directory]::Move($pending, $result)
Write-Output $result
