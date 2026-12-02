param(
  [ValidateSet('bay-hai', 'hai-soc', 'both')][string]$Store = 'hai-soc',
  [switch]$ApplySampleRestore,
  [switch]$ReconcileSample,
  [switch]$IamStatus,
  [string]$ExportBackup,
  [string]$VerifyBackup,
  [ValidatePattern('^drill-[a-f0-9]{32}$')][string]$DrillId,
  [string]$Gcloud = (Join-Path $env:LOCALAPPDATA 'Google/Cloud SDK/google-cloud-sdk/bin/gcloud.cmd')
)

$ErrorActionPreference = 'Stop'
if (@($IamStatus.IsPresent, $ApplySampleRestore.IsPresent, $ReconcileSample.IsPresent, [bool]$ExportBackup, [bool]$VerifyBackup).Where({ $_ }).Count -gt 1) {
  throw 'Chỉ chọn một chế độ IAM, khôi phục, xuất hoặc kiểm tra bản sao.'
}
if ($ReconcileSample -and !$DrillId) { throw 'Đối soát mẫu cần DrillId mới.' }
if ($Store -eq 'both' -and !$ReconcileSample) { throw 'Chỉ đối soát mẫu mới hỗ trợ cả hai cửa hàng.' }
if ($DrillId -and ($IamStatus -or $ExportBackup -or $VerifyBackup)) { throw 'DrillId chỉ dùng khi xem trước hoặc khôi phục mẫu.' }
$entry = Join-Path $PSScriptRoot 'restore-super-admin-staging.mjs'
if ($VerifyBackup) {
  $file = (Resolve-Path -LiteralPath $VerifyBackup).Path
  & node $entry 'verify' $Store $file
  if ($LASTEXITCODE -ne 0) { throw 'Bản sao chưa qua kiểm tra.' }
  return
}
$project = 'vlxd-staging'
$writer = 'vlxd-staging-admin-qa@vlxd-staging.iam.gserviceaccount.com'
$reader = 'vlxd-staging-probe@vlxd-staging.iam.gserviceaccount.com'
$role = 'VLXDStagingTransactionQa'
$fullRole = "projects/$project/roles/$role"
$perms = @('datastore.databases.get', 'datastore.entities.create', 'datastore.entities.get',
  'datastore.entities.list', 'datastore.entities.update')
if (!(Test-Path -LiteralPath $Gcloud -PathType Leaf)) { throw 'Cần gcloud.cmd đã cài.' }
function Invoke-Gcloud($Arguments) {
  $result = & $Gcloud @Arguments
  if ($LASTEXITCODE -ne 0) { throw "gcloud thất bại: $($Arguments[0..1] -join ' ')." }
  return $result
}
$billing = Invoke-Gcloud @('billing', 'projects', 'describe', $project, '--format=value(billingEnabled)', '--quiet')
if ("$billing" -ne 'False') { throw 'Không xác minh được billing staging đang tắt.' }
$identity = Invoke-Gcloud @('iam', 'service-accounts', 'describe', $writer, "--project=$project", '--format=json', '--quiet') | ConvertFrom-Json
$definition = Invoke-Gcloud @('iam', 'roles', 'describe', $role, "--project=$project", '--format=json', '--quiet') | ConvertFrom-Json
$policy = Invoke-Gcloud @('projects', 'get-iam-policy', $project, '--format=json', '--quiet') | ConvertFrom-Json
if ($identity.email -ne $writer -or $identity.disabled -eq $true -or $definition.name -ne $fullRole -or
    @(Compare-Object $perms $definition.includedPermissions).Count -ne 0) { throw 'Tài khoản hoặc role staging sai phạm vi.' }
if (@($policy.bindings | Where-Object { $_.members -contains "serviceAccount:$writer" }).Count) {
  throw 'Đã có binding cho tài khoản ghi staging. Dừng để kiểm tra quyền hiện hành.'
}
if ($IamStatus) {
  $accountPolicy = Invoke-Gcloud @('iam', 'service-accounts', 'get-iam-policy', $writer, "--project=$project", '--format=json', '--quiet') | ConvertFrom-Json
  if (@($accountPolicy.bindings | Where-Object { $_.condition.title -like 'vlxd-restore-*' }).Count) {
    throw 'Còn binding mượn danh do quy trình khôi phục tạo trên tài khoản staging.'
  }
  [pscustomobject]@{ project = $project; billing = $false; writer = $writer; bound = $false; temporaryImpersonation = $false; permissions = $perms }
  return
}

$node = (Get-Command node).Source
function Run-Restore($Action, $ServiceAccount, $FilePath) {
  $tokenArgs = @('auth', 'print-access-token', "--project=$project", "--impersonate-service-account=$ServiceAccount", '--lifetime=600s', '--quiet')
  if ($Action -in 'apply','reconcile') {
    $ready = $false
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
      $token = & $Gcloud @tokenArgs 2>$null
      if ($LASTEXITCODE -eq 0 -and $token -and $token -isnot [array]) {
        try {
          $marker = Invoke-RestMethod 'https://firestore.googleapis.com/v1/projects/vlxd-staging/databases/(default)/documents/staging_checks/iam_probe' `
            -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 8
          if ($marker.fields.kind.stringValue -ne 'synthetic-v1') { throw 'Sai marker staging.' }
          $ready = $true
          break
        } catch {
          if ($_.Exception.Response.StatusCode.value__ -notin 401, 403) { throw }
        }
      }
      Start-Sleep -Seconds 4
    }
    if (!$ready) { throw 'Binding IAM staging chưa có hiệu lực. Lệnh không ghi dữ liệu.' }
  } else {
    $token = Invoke-Gcloud $tokenArgs
  }
  if (!$token -or $token -is [array]) { throw 'Thiếu OAuth ngắn hạn.' }
  $arguments = @($Action, $Store)
  if ($FilePath) { $arguments += $FilePath }
  if ($DrillId) { $arguments += $DrillId }
  $token | & $node $entry @arguments
  if ($LASTEXITCODE -ne 0) { throw "Khôi phục staging dừng ở bước $Action." }
}
if ($ExportBackup) {
  $file = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ExportBackup)
  if (Test-Path -LiteralPath $file) { throw 'Tệp đích đã tồn tại. Chọn đường dẫn mới.' }
  Run-Restore 'export' $reader $file
  return
}
Run-Restore 'preview' $reader
if (!$ApplySampleRestore -and !$ReconcileSample) { return }

$operator = Invoke-Gcloud @('auth', 'list', '--filter=status:ACTIVE', '--format=value(account)', '--quiet')
if (!$operator -or $operator -is [array] -or $operator -notmatch '^[^\s@]+@[^\s@]+$') { throw 'Cần đúng một tài khoản người vận hành gcloud.' }
$expiry = [DateTime]::UtcNow.AddMinutes(30).ToString('yyyy-MM-ddTHH:mm:ssZ')
$nonce = [Guid]::NewGuid().ToString('N')
$condition = "--condition=expression=request.time < timestamp('$expiry'),title=vlxd-restore-$nonce"
$operatorArgs = @($writer, "--project=$project", "--member=user:$operator", '--role=roles/iam.serviceAccountTokenCreator', $condition, '--format=value(version)', '--quiet')
$writerArgs = @($project, "--member=serviceAccount:$writer", "--role=$fullRole", $condition, '--format=value(version)', '--quiet')
$operatorGranted = $false
$writerGranted = $false
try {
  $null = Invoke-Gcloud (@('iam', 'service-accounts', 'add-iam-policy-binding') + $operatorArgs)
  $operatorGranted = $true
  $null = Invoke-Gcloud (@('projects', 'add-iam-policy-binding') + $writerArgs)
  $writerGranted = $true
  $writeAction = if ($ReconcileSample) { 'reconcile' } else { 'apply' }
  Run-Restore $writeAction $writer
} finally {
  try {
    if ($writerGranted) { $null = Invoke-Gcloud (@('projects', 'remove-iam-policy-binding') + $writerArgs) }
  } finally {
    if ($operatorGranted) { $null = Invoke-Gcloud (@('iam', 'service-accounts', 'remove-iam-policy-binding') + $operatorArgs) }
  }
}
