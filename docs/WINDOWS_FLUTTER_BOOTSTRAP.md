# Windows Flutter/Android Bootstrap Wiki

Updated: 2026-04-23

This page records the environment work needed to build the DeepMusic Flutter Android app on Windows. It is based on the successful local setup in `C:\Users\sun\AI\deepmusic`.

## Verified Result

The Android debug build passed with:

```powershell
cd C:\Users\sun\AI\deepmusic\mobile
flutter build apk --debug
```

Output APK:

```text
C:\Users\sun\AI\deepmusic\mobile\build\app\outputs\flutter-apk\app-debug.apk
```

The verified local APK was about 148.5 MB.

## Installed Toolchain

| Tool | Local value |
| --- | --- |
| Flutter SDK | `C:\Users\sun\AI\flutter` |
| Flutter channel | `stable` |
| Flutter version verified | `3.41.7` |
| Dart version verified | `3.11.5` |
| JDK | `C:\Program Files\Eclipse Adoptium\jdk-17.0.18.8-hotspot` |
| Android SDK | `C:\Users\sun\AppData\Local\Android\Sdk` |
| Android packages used | platform-tools, platforms 33/34/35/36, build-tools 35.0.0, build-tools 28.0.3, CMake 3.22.1 |

Android's official command-line tools are distributed from the Android Studio download page. As of this setup, the Windows command-line tools package shown by Android Developers is `commandlinetools-win-14742923_latest.zip`. See the official page before refreshing the script default: [Android Studio downloads](https://developer.android.com/studio).

## One-Key Script

Run from the repository root:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\scripts\bootstrap-windows.ps1
```

Useful options:

```powershell
# Prepare tools and dependencies, but skip the final APK build
.\scripts\bootstrap-windows.ps1 -SkipBuild

# Use a different Flutter SDK location
.\scripts\bootstrap-windows.ps1 -FlutterRoot C:\Users\sun\AI\flutter

# Reuse a different Android SDK root
.\scripts\bootstrap-windows.ps1 -AndroidSdkRoot C:\Android\Sdk

# Override the Android command-line tools ZIP if Google changes the latest package
.\scripts\bootstrap-windows.ps1 -CmdlineToolsUrl https://dl.google.com/android/repository/commandlinetools-win-14742923_latest.zip

# Also run the Flutter integration test on an already-running emulator
.\scripts\bootstrap-windows.ps1 -SkipBuild -RunE2e
```

The script is intentionally conservative. It does not delete an existing Flutter SDK or Android SDK. If it needs to modify `PATH`, `JAVA_HOME`, `ANDROID_HOME`, or `ANDROID_SDK_ROOT`, it writes user-level environment variables and also updates the current shell process.

## Manual Steps Performed

1. Installed JDK 17 with `winget`.
2. Cloned Flutter stable into `C:\Users\sun\AI\flutter`.
3. Added `C:\Users\sun\AI\flutter\bin` to the user `PATH`.
4. Downloaded Android SDK command-line tools into `%LOCALAPPDATA%\Android\Sdk\cmdline-tools\latest`.
5. Set `ANDROID_HOME` and `ANDROID_SDK_ROOT`.
6. Installed Android SDK packages with `sdkmanager`.
7. Accepted Android SDK licenses.
8. Added Gradle mirror handling for plugin subprojects that still use `buildscript.repositories`.
9. Added project-level Android dependency mirrors in `mobile/android/build.gradle.kts`.
10. Ran `flutter pub get`, `flutter test`, `flutter analyze --no-fatal-warnings --no-fatal-infos`, and `flutter build apk --debug`.
11. Installed Android Emulator, created `DeepMusic_API35`, and verified the APK on `emulator-5554`.
12. Added Flutter `integration_test` coverage for registration, navigation, profile, MIDI device page, and logout.

## Gradle Mirror Notes

Some Flutter plugins in this project use older Android Gradle build files. During setup, direct access to Google Maven and Maven Central failed with TLS handshake errors. The working setup uses two layers:

1. Project dependency mirrors in `mobile/android/build.gradle.kts`:

```kotlin
allprojects {
    repositories {
        maven("https://maven.aliyun.com/repository/google")
        maven("https://maven.aliyun.com/repository/public")
        google()
        mavenCentral()
    }
}
```

2. User Gradle init script at `C:\Users\sun\.gradle\init.gradle`:

```groovy
allprojects {
    buildscript.repositories {
        maven { url = uri('https://maven.aliyun.com/repository/google') }
        maven { url = uri('https://maven.aliyun.com/repository/public') }
    }
}
```

Do not add custom `maven(...)` entries to `pluginManagement.repositories` in `mobile/android/settings.gradle.kts` unless the Gradle repository mode is also reviewed. In this project, that caused plugin resolution to fail.

## Validation Commands

Backend:

```powershell
cd C:\Users\sun\AI\deepmusic\server
npm install
npm run lint
npm run build
npm test -- --runInBand --passWithNoTests
```

Flutter:

```powershell
cd C:\Users\sun\AI\deepmusic\mobile
flutter doctor -v
flutter pub get
flutter test
flutter analyze --no-fatal-warnings --no-fatal-infos
flutter build apk --debug
```

Flutter integration test:

```powershell
cd C:\Users\sun\AI\deepmusic\server
$env:DATABASE_URL="file:./dev.db"
$env:JWT_SECRET="deepmusic-dev-secret"
$env:PORT="3010"
npm run build
node dist/index.js

cd C:\Users\sun\AI\deepmusic\mobile
flutter test integration_test/app_e2e_test.dart -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:3010/api
```

The same E2E path can be launched through the bootstrap script after `emulator-5554` is running:

```powershell
.\scripts\bootstrap-windows.ps1 -SkipBuild -RunE2e
```

## Known Warnings

- `flutter analyze --no-fatal-warnings --no-fatal-infos` exits successfully, but the project still has lint warnings and info-level items.
- `flutter build web --debug` does not work yet because the Flutter web platform has not been generated for this app.
- Android SDK may show a warning about `cmdline-tools;latest` being found in `latest-2` if `sdkmanager` previously installed a duplicate command-line tools package. The successful APK build was not blocked by this.
