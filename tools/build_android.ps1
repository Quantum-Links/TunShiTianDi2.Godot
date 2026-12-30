# Windows release build. Use -CreateSigningKey once, only for the first release.
[CmdletBinding()]
param(
    [string]$Godot = $env:GODOT,
    [string]$Sdk = $env:ANDROID_HOME,
    [string]$Jdk = $env:JAVA_HOME,
    [switch]$CreateSigningKey
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'build/android'
$Godot = & (Join-Path $PSScriptRoot 'resolve_godot.ps1') -Godot $Godot
if (!$Sdk) { $Sdk = $env:ANDROID_SDK_ROOT }
if (!$Sdk) { $Sdk = Join-Path $env:LOCALAPPDATA "Android/Sdk" }
if (!$Jdk) {
    $java = Get-Command java.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$java) { throw 'Specify -Jdk or set JAVA_HOME.' }
    $Jdk = Split-Path -Parent (Split-Path -Parent $java.Source)
}
$buildTools = Join-Path $Sdk 'build-tools/36.1.0'
$java = Join-Path $Jdk 'bin/java.exe'
$tool = Join-Path $Jdk 'bin/keytool.exe'
$signer = Join-Path $buildTools 'lib/apksigner.jar'
$align = Join-Path $buildTools 'zipalign.exe'
$aapt = Join-Path $buildTools 'aapt.exe'
foreach ($file in $java,$tool,$signer,$align,$aapt) {
    if (!(Test-Path -LiteralPath $file)) { throw "Missing build dependency: $file" }
}
$signingDir = "$env:USERPROFILE/.android/TunShiTianDi2"
$key = Join-Path $signingDir 'release.p12'
$pass = Join-Path $signingDir 'release.dpapi'
if ($CreateSigningKey) {
    if ((Test-Path $key) -or (Test-Path $pass)) { throw 'Signing credentials already exist. Omit -CreateSigningKey.' }
} elseif (!(Test-Path $key) -or !(Test-Path $pass)) {
    throw 'Restore your signing credentials. Only use -CreateSigningKey for a new application.'
}
$versionLine = Select-String '^version/name="([0-9.]+)"' -Path "$root/export_presets.cfg"
$version = $versionLine.Matches[0].Groups[1].Value
$tag = if ($version -match '^\d+\.\d+$') { "$version.0" } else { $version }
$name = "signed-$PID.apk"
$package = "吞食天地2-原版AI版-v$tag-Android-arm64.apk"
New-Item -ItemType Directory -Path $out -Force | Out-Null
Push-Location $out
try {
    # The native SDK tools need a relative filename on Windows when the checkout uses CJK characters.
    $unsigned = "unsigned-$PID.apk"
    & $Godot --headless --path $root --export-release "Android $version arm64" "$out/$unsigned" > export.log
    if ($LASTEXITCODE -ne 0 -or !(Test-Path $unsigned) -or (Select-String 'ERROR:' export.log)) {
        throw 'Godot export failed. Check export.log, Android SDK paths and the 4.8 templates.'
    }
    if ($CreateSigningKey) {
        New-Item -ItemType Directory -Path $signingDir -Force | Out-Null
        $bytes = New-Object byte[] 32
        $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
        try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
        $env:TSTD2_APK_SIGN = [Convert]::ToBase64String($bytes)
        ConvertTo-SecureString $env:TSTD2_APK_SIGN -AsPlainText -Force | ConvertFrom-SecureString | Set-Content $pass -Encoding ASCII
        & $tool -genkeypair -keystore $key -storetype PKCS12 -storepass:env TSTD2_APK_SIGN -keypass:env TSTD2_APK_SIGN -alias release -keyalg RSA -keysize 3072 -validity 12000 -dname 'CN=TunShiTianDi2 Android'
        if ($LASTEXITCODE -ne 0) { throw 'Key generation failed' }
    } else {
        $secret = Get-Content $pass | ConvertTo-SecureString
        $env:TSTD2_APK_SIGN = [Net.NetworkCredential]::new('', $secret).Password
    }
    & $java -jar $signer sign --ks $key --ks-key-alias release --ks-pass env:TSTD2_APK_SIGN --v4-signing-enabled false --out $name $unsigned
    if ($LASTEXITCODE -ne 0) { throw 'Signing failed' }
    Remove-Item Env:TSTD2_APK_SIGN
    & $java -jar $signer verify --verbose --print-certs $name > verify.log
    if ($LASTEXITCODE -ne 0) { throw 'APK signature verification failed' }
    & $align -c -P 16 4 $name
    if ($LASTEXITCODE -ne 0) { throw 'APK alignment check failed' }
    $info = & $aapt dump badging $name
    if ($LASTEXITCODE -ne 0 -or $info -match '^application-debuggable' -or
            !($info -match "^package: name='com.quantumlinks.tunshitiandi2'.*versionName='$version'")) { throw 'Unexpected Android package' }
    $nativeCode = ($info -match '^native-code:') -join ' '
    if ($nativeCode -notmatch "^native-code:\s+'arm64-v8a'\s*$") {
        throw "Expected an ARM64-only APK. aapt reported: $nativeCode"
    }
    $info | Set-Content badging.txt -Encoding UTF8
    $hash = (Get-FileHash $name -Algorithm SHA256).Hash.ToLowerInvariant()
    Copy-Item -LiteralPath $name -Destination $package -Force
    "$hash  $package" | Set-Content -LiteralPath "$package.sha256" -Encoding UTF8
    Remove-Item -LiteralPath $name
    Remove-Item -LiteralPath $unsigned
    Write-Host "Verified $out/$package"
    Write-Host "SHA-256 $hash"
} finally {
    Remove-Item Env:TSTD2_APK_SIGN -ErrorAction SilentlyContinue
    Pop-Location
}
