$ErrorActionPreference = 'Stop'
$env:JAVA_HOME = 'D:\jdk21'
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
$firebase = "$env:APPDATA\npm\node_modules\firebase-tools\lib\bin\firebase.js"
if (!(Test-Path -LiteralPath "$env:JAVA_HOME\bin\java.exe") -or !(Test-Path -LiteralPath $firebase)) { throw 'Java 21 or Firebase CLI not found.' }
Push-Location -LiteralPath $PSScriptRoot
try {
    $env:GCLOUD_PROJECT = 'demo-vlxd-epoch'
    node $firebase emulators:exec --only firestore,auth --project demo-vlxd-epoch --config firebase.epoch.json 'node --test epoch-rules.test.mjs'
    if ($LASTEXITCODE -ne 0) { throw 'Epoch rules test failed. Nothing deployed.' }
    Write-Host 'EPOCH_RULES_EMULATOR_OK - no deployment' -ForegroundColor Green
} finally {
    Remove-Item Env:GCLOUD_PROJECT -ErrorAction SilentlyContinue
    Pop-Location
}
