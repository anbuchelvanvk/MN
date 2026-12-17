# Builds a release: one small APK per phone type, the Google Play bundle
# (releases\MN-Family-v<version>-play.aab), plus the web app, and puts
# the phone APK on the website for the in-app "Update" button.
#   powershell -ExecutionPolicy Bypass -File tools\build_release.ps1
# Then:  firebase deploy --only hosting
#        node tools\publish_release.mjs tools\service-account.json <version>
$ErrorActionPreference = 'Stop'
$flutter = "$env:USERPROFILE\flutter\bin\flutter.bat"
$version = (Select-String -Path pubspec.yaml -Pattern '^version:\s*([\d.]+)').Matches[0].Groups[1].Value

# One APK per processor type (about 30 MB each instead of 85 MB for all three).
& $flutter build apk --release --split-per-abi
if ($LASTEXITCODE -ne 0) { throw 'The APK build failed.' }
$apks = 'build\app\outputs\flutter-apk'
Copy-Item "$apks\app-arm64-v8a-release.apk" "releases\MN-Family-v$version.apk" -Force       # almost every phone
Copy-Item "$apks\app-armeabi-v7a-release.apk" "releases\MN-Family-v$version-old-phones.apk" -Force

# Google Play takes an App Bundle (.aab), not APKs: Play makes the right one per
# phone. STORE=play makes the Update button open the Play page instead of
# downloading an APK (Play forbids apps updating themselves).
& $flutter build appbundle --release --dart-define=STORE=play
if ($LASTEXITCODE -ne 0) { throw 'The App Bundle build failed.' }
Copy-Item 'build\app\outputs\bundle\release\app-release.aab' "releases\MN-Family-v$version-play.aab" -Force

# Flutter keeps the list of web plugins from an earlier build and does not
# remake it when a plugin is added: the 1.5.42 website went out without the
# file picker ("MissingPluginException ... filepicker" on Upload). Deleting
# only that list is not enough (the build then cannot find it), so the cached
# build folders go and the build makes everything fresh.
Get-ChildItem .dart_tool\flutter_build -Directory -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force

# Web app, fully optimised. This Flutter version leaves minifying OFF unless
# asked (its hidden --minify flag defaults to false): 21 MB of JS instead of 7.
& $flutter build web --release -O 4 --minify  # --minify must be explicit on this Flutter version
if ($LASTEXITCODE -ne 0) { throw 'The web build failed.' }

# The download behind the in-app Update button. Copied after the web build so
# the web app's offline cache never includes it.
New-Item -ItemType Directory -Force build\web\downloads | Out-Null
Copy-Item "releases\MN-Family-v$version.apk" build\web\downloads\MN-Family.apk -Force
Write-Host "Built $version. Next: firebase deploy --only hosting, then node tools\publish_release.mjs tools\service-account.json $version"
