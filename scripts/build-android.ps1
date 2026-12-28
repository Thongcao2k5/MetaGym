param(
  [Parameter(Mandatory = $true)]
  [ValidateRange(1, 2100000000)]
  [int]$BuildNumber,
  [ValidateSet('debug', 'release')]
  [string]$Mode = 'debug',
  [string]$ApiBaseUrl = 'https://metagym-api.onrender.com/api/v1',
  [string]$FlutterCommand = 'flutter.bat'
)

$ErrorActionPreference = 'Stop'
$apiUri = $null
if (-not [Uri]::TryCreate($ApiBaseUrl, [UriKind]::Absolute, [ref]$apiUri) -or
    $apiUri.Scheme -ne 'https' -or $apiUri.UserInfo) {
  throw 'ApiBaseUrl must be an absolute HTTPS URL without credentials.'
}

Push-Location (Join-Path $PSScriptRoot '../mobile-app')
try {
  & $FlutterCommand build apk "--$Mode" "--build-number=$BuildNumber" `
    --dart-define=APP_ENV=production `
    --dart-define=ENABLE_FACE_ID=true `
    "--dart-define=API_BASE_URL=$ApiBaseUrl"
  if ($LASTEXITCODE -ne 0) { throw "Flutter APK build failed ($LASTEXITCODE)." }
} finally {
  Pop-Location
}
