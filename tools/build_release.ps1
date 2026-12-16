# Builds a release: one small APK per phone type, plus the web app, and puts
# the phone APK on the website for the in-app "Update" button.
#   powershell -ExecutionPolicy Bypass -File tools\build_release.ps1
# Then:  firebase deploy --only hosting
#        node tools\publish_release.mjs tools\service-account.json <version>
$ErrorActionPreference = 'Stop'
$flutter = "$env:USERPROFILE\flutter\bin\flutter.bat"
$version = (Select-String -Path pubspec.yaml -Pattern '^version:\s*([\d.]+)').Matches[0].Groups[1].Value

# One APK per processor type (about 30 MB each instead of 85 MB for all three).
& $flutter build apk --release --split-per-abi
$apks = 'build\app\outputs\flutter-apk'
Copy-Item "$apks\app-arm64-v8a-release.apk" "releases\MN-Family-v$version.apk" -Force       # almost every phone
Copy-Item "$apks\app-armeabi-v7a-release.apk" "releases\MN-Family-v$version-old-phones.apk" -Force

# Web app, fully optimised. This Flutter version leaves minifying OFF unless
# asked (its hidden --minify flag defaults to false): 21 MB of JS instead of 7.
& $flutter build web --release -O 4 --minify  # --minify must be explicit on this Flutter version

# The download behind the in-app Update button. Copied after the web build so
# the web app's offline cache never includes it.
New-Item -ItemType Directory -Force build\web\downloads | Out-Null
Copy-Item "releases\MN-Family-v$version.apk" build\web\downloads\MN-Family.apk -Force
Write-Host "Built $version. Next: firebase deploy --only hosting, then node tools\publish_release.mjs tools\service-account.json $version"
