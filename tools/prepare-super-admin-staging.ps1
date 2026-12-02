param(
  [string]$Email,
  [switch]$EnableAdminAlias,
  [switch]$Template,
  [string]$Output = (Join-Path ([IO.Path]::GetTempPath()) ('vlxd-super-admin-staging-' + [guid]::NewGuid().ToString('N'))),
  [string]$Gcloud = (Join-Path $env:LOCALAPPDATA 'Google/Cloud SDK/google-cloud-sdk/bin/gcloud.cmd')
)

$ErrorActionPreference = 'Stop'
$project = 'vlxd-staging'
$workspace = Split-Path -Parent $PSScriptRoot
$source = Join-Path $workspace 'super_admin'
$outputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
if (Test-Path -LiteralPath $outputPath) { throw 'Chọn thư mục đầu ra mới.' }
if ($Template -and ($Email -or $EnableAdminAlias)) { throw 'Mẫu cấu hình không nhận tài khoản staging.' }
if (!$Template -and (!$Email -or !(Test-Path -LiteralPath $Gcloud -PathType Leaf))) {
  throw 'Cần email tài khoản thử staging và gcloud.cmd đã cài.'
}

$release = Get-Content -LiteralPath (Join-Path $source 'super_admin/release-policy.mjs') -Raw
if ($release -notmatch '(?m)^export const RELEASE_READY\s*=\s*false;') {
  throw 'Candidate phải giữ RELEASE_READY=false.'
}
$gateway = Get-Content -LiteralPath (Join-Path $source 'integration/gateway.mjs') -Raw
if ($gateway -notmatch '\bfunction sharedGateway\(') { throw 'Candidate thiếu sharedGateway.' }
if ($gateway -notmatch '(?m)^export\s*\{\s*sharedGateway\s*\};') {
  $gateway += "`nexport { sharedGateway };`n"
}

$config = @{
  name = 'vlxd-super-admin-staging'
  main = 'staging-super-admin-worker.mjs'
  compatibility_date = '2026-11-26'
  compatibility_flags = @('nodejs_compat')
  workers_dev = $false
  preview_urls = $false
  observability = @{ enabled = $false }
  assets = @{ directory = './candidate/integration/public'; binding = 'ASSETS'; run_worker_first = $true }
  durable_objects = @{ bindings = @(@{ name = 'SAMPLE_STATE'; class_name = 'SampleState' }) }
  migrations = @(@{ tag = 'v1'; new_sqlite_classes = @('SampleState') })
  vars = @{ STAGING_PROJECT_ID = $project; STAGING_ADMIN_UID = ''; STAGING_ADMIN_EMAIL = ''; STAGING_FIREBASE_API_KEY = ''; STAGING_WRITE_MODE = 'locked' }
}
if ($Template) {
  [IO.Directory]::CreateDirectory($outputPath) | Out-Null
  [IO.File]::WriteAllText((Join-Path $outputPath 'wrangler.json.example'), ($config | ConvertTo-Json -Depth 10))
  Write-Output $outputPath
  return
}

$billing = & $Gcloud billing projects describe $project --format='value(billingEnabled)' --quiet
if ($LASTEXITCODE -ne 0 -or "$billing" -ne 'False') { throw 'Không xác minh được billing staging đang tắt.' }
$token = & $Gcloud auth print-access-token "--project=$project" --quiet
if ($LASTEXITCODE -ne 0 -or !$token -or $token -is [array]) { throw 'Phiên gcloud hiện tại không đọc được staging.' }
$headers = @{ Authorization = "Bearer $token"; 'x-goog-user-project' = $project }
$firebase = "https://firebase.googleapis.com/v1beta1/projects/$project"
$apps = (Invoke-RestMethod "$firebase/webApps" -Headers $headers -TimeoutSec 20).apps
$webApp = @($apps | Where-Object { $_.displayName -eq 'VLXD Edge Offline QA' })
if ($webApp.Count -ne 1) { throw 'Không xác định được đúng một Firebase Web App thử nghiệm.' }
$web = Invoke-RestMethod "$firebase/webApps/$($webApp[0].appId)/config" -Headers $headers -TimeoutSec 20
if ($web.projectId -ne $project -or $web.apiKey -cnotmatch '^AIza[0-9A-Za-z_-]{35}$') {
  throw 'Firebase Web config không khớp staging.'
}
$lookup = @{ email = @($Email.Trim().ToLowerInvariant()) } | ConvertTo-Json -Compress
$accounts = Invoke-RestMethod "https://identitytoolkit.googleapis.com/v1/projects/$project/accounts:lookup" `
  -Method Post -Headers $headers -ContentType 'application/json' -Body $lookup -TimeoutSec 20
$tester = @($accounts.users | Where-Object { $_.email -eq $Email.Trim() -and !$_.disabled -and $_.localId })
if ($tester.Count -ne 1) { throw 'Không xác định được đúng một tài khoản thử staging đang hoạt động.' }
if ($EnableAdminAlias) {
  $aliasEmail = 'admin@accounts.vlxd-staging.invalid'
  $aliasLookup = @{ email = @($aliasEmail) } | ConvertTo-Json -Compress
  $matches = (Invoke-RestMethod "https://identitytoolkit.googleapis.com/v1/projects/$project/accounts:lookup" `
    -Method Post -Headers $headers -ContentType 'application/json' -Body $aliasLookup -TimeoutSec 20).users
  $alias = @($matches | Where-Object { $_.email -eq $aliasEmail -and !$_.disabled -and $_.localId })
  if ($alias.Count -ne 1 -or $alias[0].localId -eq $tester[0].localId) { throw 'Thiếu tài khoản alias riêng của staging.' }
  $config.vars.STAGING_ALIAS_UID = $alias[0].localId
}

$html = Get-Content -LiteralPath (Join-Path $source 'integration/public/index.html') -Raw
if (!$html.Contains('<p id="login-help"')) { throw 'Candidate thiếu vị trí chèn nút đặt mật khẩu staging.' }
$reset = '<button id="staging-password-reset" type="button">Đặt mật khẩu staging</button><p id="staging-password-status" role="status"></p><script type="module" src="/staging-super-admin-reset.js"></script>'
$html = $html.Replace('<p id="login-help"', "$reset<p id=`"login-help`"")
$emailInput = 'id="email" type="email"'
if (!$html.Contains($emailInput)) { throw 'Candidate thiếu ô đăng nhập.' }
$html = $html.Replace($emailInput, 'id="email" type="text" autocapitalize="off" spellcheck="false"')

$app = Get-Content -LiteralPath (Join-Path $source 'integration/public/app.js') -Raw
$loginIdentity = "state.config.accessKeyRequired&&email==='admin'?'admin@accounts.bayhai.invalid':email"
$navStart = '  $(''login-form'').hidden'
if (!$app.Contains($loginIdentity) -or !$app.Contains($navStart)) { throw 'Candidate thiếu luồng đăng nhập staging.' }
$app = $app.Replace($loginIdentity, "email==='admin'&&state.config.loginAlias?state.config.loginAlias:$loginIdentity")
$stagingLabels = @'
  if (state.config.staging && state.config.readOnly) {
    if (state.config.loginAlias) {
      $('email').type = 'text';
      $('email').placeholder = 'admin hoặc email';
    }
    $('mode').textContent = 'DỮ LIỆU MẪU — CHỈ XEM';
    $('aside-mode').textContent = 'Bảy Hải · Hai Sóc · Chỉ xem dữ liệu mẫu';
    $('banner').textContent = 'Bạn đang xem dữ liệu mẫu trên staging. Thao tác ghi đang khóa.';
  }
'@
$app = $app.Replace($navStart, "$stagingLabels`n$navStart")

$serverFiles = @('auth-directory.mjs', 'auth-lifecycle.mjs', 'bridge.mjs', 'core.mjs', 'demo.mjs',
  'full-control-final.mjs', 'operations.mjs', 'privileged-rest.mjs', 'profile-admin.mjs', 'refund-vouchers.mjs',
  'release-policy.mjs', 'service-account.mjs', 'state.mjs', 'workflows.mjs', 'public/unit-edit.js')
$browserFiles = @('admin-ui.js', 'app.js', 'business-ui.js', 'form-ui.js', 'friendly-ui.js',
  'icon-192.png', 'icon-512.png', 'icon-maskable.png', 'manifest.webmanifest', 'pwa.js',
  'style.css', 'sw.js', 'unit-edit.js', 'workflow-ui.js', 'quote-files.js')
$candidateFiles = @('integration/domain-js.mjs', 'integration/generated/domain_web.js') +
  @($serverFiles | ForEach-Object { "super_admin/$_" }) + @($browserFiles | ForEach-Object { "integration/public/$_" })
foreach ($file in $candidateFiles) {
  if (!(Test-Path -LiteralPath (Join-Path $source $file) -PathType Leaf)) { throw "Candidate thiếu $file." }
}
foreach ($file in $candidateFiles) {
  $destination = Join-Path $outputPath "candidate/$file"
  [IO.Directory]::CreateDirectory((Split-Path -Parent $destination)) | Out-Null
  Copy-Item -LiteralPath (Join-Path $source $file) -Destination $destination
}
foreach ($file in @('staging-admin-session.mjs', 'staging-super-admin-worker.mjs', 'staging-super-admin-sample-auth.mjs')) {
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $outputPath
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'staging-super-admin-reset.js') -Destination (Join-Path $outputPath 'candidate/integration/public')
[IO.File]::WriteAllText((Join-Path $outputPath 'candidate/integration/gateway.mjs'), $gateway)
[IO.File]::WriteAllText((Join-Path $outputPath 'candidate/integration/public/index.html'), $html)
[IO.File]::WriteAllText((Join-Path $outputPath 'candidate/integration/public/app.js'), $app)

$config.account_id = '161df693ed915db399ca606af5884fcd'
$config.workers_dev = $true
$config.vars.STAGING_ADMIN_UID = $tester[0].localId
$config.vars.STAGING_ADMIN_EMAIL = $tester[0].email
$config.vars.STAGING_FIREBASE_API_KEY = $web.apiKey
[IO.File]::WriteAllText((Join-Path $outputPath 'wrangler.json'), ($config | ConvertTo-Json -Depth 10))
Write-Output $outputPath
