[CmdletBinding()]
param(
    [string]$ProjectRoot = '',
    [string]$FlutterRoot = (Join-Path $env:USERPROFILE 'AI\flutter'),
    [string]$AndroidSdkRoot = (Join-Path $env:LOCALAPPDATA 'Android\Sdk'),
    [string]$CmdlineToolsUrl = 'https://dl.google.com/android/repository/commandlinetools-win-14742923_latest.zip',
    [string]$E2eDeviceId = 'emulator-5554',
    [int]$E2eServerPort = 3010,
    [switch]$SkipAndroidLicenses,
    [switch]$SkipBuild,
    [switch]$RunE2e
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
    $ProjectRoot = (Resolve-Path (Join-Path $scriptRoot '..')).Path
}

function Write-Step {
    param([string]$Message)
    Write-Host ""
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Test-Command {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Add-UserPath {
    param([string]$PathToAdd)

    if (-not (Test-Path $PathToAdd)) {
        return
    }

    $currentUserPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $parts = @()
    if ($currentUserPath) {
        $parts = $currentUserPath -split ';' | Where-Object { $_ }
    }

    if ($parts -notcontains $PathToAdd) {
        [Environment]::SetEnvironmentVariable('Path', ($parts + $PathToAdd -join ';'), 'User')
    }

    $processParts = $env:Path -split ';' | Where-Object { $_ }
    if ($processParts -notcontains $PathToAdd) {
        $env:Path = $PathToAdd + ';' + $env:Path
    }
}

function Invoke-External {
    param(
        [string]$FilePath,
        [string[]]$Arguments,
        [string]$WorkingDirectory = $ProjectRoot
    )

    Push-Location $WorkingDirectory
    try {
        & $FilePath @Arguments
        if ($LASTEXITCODE -ne 0) {
            throw "Command failed: $FilePath $($Arguments -join ' ')"
        }
    } finally {
        Pop-Location
    }
}

function Install-Jdk17 {
    Write-Step "Checking JDK 17"

    $knownJdks = @(
        $env:JAVA_HOME,
        'C:\Program Files\Eclipse Adoptium\jdk-17.0.18.8-hotspot'
    ) | Where-Object { $_ }

    foreach ($jdkRoot in $knownJdks) {
        if (Test-Path (Join-Path $jdkRoot 'bin\java.exe')) {
            Write-Host "JDK 17 is already available at $jdkRoot."
            return
        }
    }

    $java = Get-Command java -ErrorAction SilentlyContinue
    if ($java) {
        $versionOutput = (& java -version) 2>&1 | Out-String
        if ($versionOutput -match 'version "17\.|openjdk version "17\.') {
            Write-Host "JDK 17 is already available."
            return
        }
    }

    if (-not (Test-Command winget)) {
        Write-Warning "winget was not found. Install JDK 17 manually, then rerun this script."
        return
    }

    Invoke-External 'winget' @(
        'install',
        '--id', 'EclipseAdoptium.Temurin.17.JDK',
        '-e',
        '--accept-package-agreements',
        '--accept-source-agreements'
    )
}

function Set-JavaEnvironment {
    Write-Step "Configuring JAVA_HOME"

    $knownJdks = @(
        'C:\Program Files\Eclipse Adoptium\jdk-17.0.18.8-hotspot'
    )

    $jdkRoot = $knownJdks | Where-Object { Test-Path (Join-Path $_ 'bin\java.exe') } | Select-Object -First 1
    if (-not $jdkRoot) {
        $java = Get-Command java -ErrorAction SilentlyContinue
        if ($java) {
            $jdkRoot = Split-Path (Split-Path $java.Source -Parent) -Parent
        }
    }

    if (-not $jdkRoot) {
        Write-Warning "Could not locate JDK. JAVA_HOME was not changed."
        return
    }

    [Environment]::SetEnvironmentVariable('JAVA_HOME', $jdkRoot, 'User')
    $env:JAVA_HOME = $jdkRoot
    Add-UserPath (Join-Path $jdkRoot 'bin')
    Write-Host "JAVA_HOME=$jdkRoot"
}

function Install-Flutter {
    Write-Step "Checking Flutter SDK"

    if (Test-Path (Join-Path $FlutterRoot 'bin\flutter.bat')) {
        Write-Host "Flutter SDK already exists at $FlutterRoot."
    } else {
        if (-not (Test-Command git)) {
            throw "git is required to clone Flutter."
        }

        New-Item -ItemType Directory -Force -Path (Split-Path $FlutterRoot -Parent) | Out-Null
        Invoke-External 'git' @('clone', '--branch', 'stable', 'https://github.com/flutter/flutter.git', $FlutterRoot)
    }

    Add-UserPath (Join-Path $FlutterRoot 'bin')
    $env:Path = (Join-Path $FlutterRoot 'bin') + ';' + $env:Path
    Invoke-External (Join-Path $FlutterRoot 'bin\flutter.bat') @('--version')
}

function Install-AndroidCommandLineTools {
    Write-Step "Checking Android command-line tools"

    $latestDir = Join-Path $AndroidSdkRoot 'cmdline-tools\latest'
    $sdkManager = Join-Path $latestDir 'bin\sdkmanager.bat'

    if (Test-Path $sdkManager) {
        Write-Host "Android command-line tools already exist at $latestDir."
    } else {
        $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('deepmusic-android-tools-' + [Guid]::NewGuid().ToString('N'))
        $zipPath = Join-Path $tempRoot 'cmdline-tools.zip'
        $extractPath = Join-Path $tempRoot 'extract'

        New-Item -ItemType Directory -Force -Path $tempRoot, $extractPath, (Split-Path $latestDir -Parent) | Out-Null
        Write-Host "Downloading $CmdlineToolsUrl"
        Invoke-WebRequest -Uri $CmdlineToolsUrl -OutFile $zipPath
        Expand-Archive -Path $zipPath -DestinationPath $extractPath -Force

        $sourceDir = Join-Path $extractPath 'cmdline-tools'
        if (-not (Test-Path $sourceDir)) {
            throw "Unexpected Android command-line tools ZIP layout."
        }

        New-Item -ItemType Directory -Force -Path $latestDir | Out-Null
        Get-ChildItem -Path $sourceDir -Force | ForEach-Object {
            Move-Item -Path $_.FullName -Destination $latestDir -Force
        }
    }

    [Environment]::SetEnvironmentVariable('ANDROID_HOME', $AndroidSdkRoot, 'User')
    [Environment]::SetEnvironmentVariable('ANDROID_SDK_ROOT', $AndroidSdkRoot, 'User')
    $env:ANDROID_HOME = $AndroidSdkRoot
    $env:ANDROID_SDK_ROOT = $AndroidSdkRoot
    Add-UserPath (Join-Path $latestDir 'bin')
    Add-UserPath (Join-Path $AndroidSdkRoot 'platform-tools')
}

function Install-AndroidPackages {
    Write-Step "Installing Android SDK packages"

    $sdkManager = Join-Path $AndroidSdkRoot 'cmdline-tools\latest\bin\sdkmanager.bat'
    if (-not (Test-Path $sdkManager)) {
        throw "sdkmanager was not found at $sdkManager."
    }

    $packages = @(
        'cmdline-tools;latest',
        'platform-tools',
        'emulator',
        'platforms;android-36',
        'platforms;android-35',
        'platforms;android-34',
        'platforms;android-33',
        'system-images;android-35;google_apis;x86_64',
        'build-tools;35.0.0',
        'build-tools;28.0.3',
        'cmake;3.22.1',
        'ndk;28.2.13676358'
    )

    Invoke-External $sdkManager (@("--sdk_root=$AndroidSdkRoot") + $packages)

    if (-not $SkipAndroidLicenses) {
        Write-Step "Accepting Android SDK licenses"
        $yes = (1..100 | ForEach-Object { 'y' }) -join "`n"
        $yes | & $sdkManager "--sdk_root=$AndroidSdkRoot" --licenses
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to accept Android SDK licenses."
        }
    }
}

function Start-DeepMusicServer {
    param([int]$Port)

    Write-Step "Starting DeepMusic API server on port $Port"

    $healthUrl = "http://127.0.0.1:$Port/health"
    try {
        Invoke-RestMethod $healthUrl -TimeoutSec 2 | Out-Null
        Write-Host "API server is already responding at $healthUrl."
        return $null
    } catch {
        # Start a new server below.
    }

    $serverRoot = Join-Path $ProjectRoot 'server'
    Invoke-External 'npm' @('run', 'build') $serverRoot

    $out = Join-Path $serverRoot 'logs\e2e-server.out.log'
    $err = Join-Path $serverRoot 'logs\e2e-server.err.log'
    New-Item -ItemType Directory -Force -Path (Split-Path $out -Parent) | Out-Null

    $psi = @{
        FilePath = 'node'
        ArgumentList = 'dist/index.js'
        WorkingDirectory = $serverRoot
        RedirectStandardOutput = $out
        RedirectStandardError = $err
        PassThru = $true
        WindowStyle = 'Hidden'
    }

    $previousPort = $env:PORT
    $previousDatabaseUrl = $env:DATABASE_URL
    $previousJwtSecret = $env:JWT_SECRET
    try {
        $env:PORT = "$Port"
        $env:DATABASE_URL = 'file:./dev.db'
        if (-not $env:JWT_SECRET) {
            $env:JWT_SECRET = 'deepmusic-dev-secret'
        }
        $process = Start-Process @psi
    } finally {
        $env:PORT = $previousPort
        $env:DATABASE_URL = $previousDatabaseUrl
        $env:JWT_SECRET = $previousJwtSecret
    }

    $deadline = (Get-Date).AddSeconds(30)
    do {
        Start-Sleep -Seconds 1
        try {
            Invoke-RestMethod $healthUrl -TimeoutSec 2 | Out-Null
            Write-Host "API server started with PID $($process.Id)."
            return $process
        } catch {
            if ($process.HasExited) {
                throw "API server exited early. See $err."
            }
        }
    } until ((Get-Date) -gt $deadline)

    throw "Timed out waiting for API server at $healthUrl."
}

function Invoke-FlutterE2e {
    Write-Step "Running Flutter integration test"

    $mobileRoot = Join-Path $ProjectRoot 'mobile'
    $adb = Join-Path $AndroidSdkRoot 'platform-tools\adb.exe'
    if (-not (Test-Path $adb)) {
        throw "adb was not found at $adb."
    }

    $devices = & $adb devices
    if (-not ($devices -match "$([regex]::Escape($E2eDeviceId))\s+device")) {
        throw "Device $E2eDeviceId is not connected. Start the emulator or connect a device, then rerun with -RunE2e."
    }

    $serverProcess = Start-DeepMusicServer -Port $E2eServerPort
    try {
        $apiBaseUrl = "http://10.0.2.2:$E2eServerPort/api"
        Invoke-External (Join-Path $FlutterRoot 'bin\flutter.bat') @(
            'test',
            'integration_test/app_e2e_test.dart',
            '-d',
            $E2eDeviceId,
            "--dart-define=API_BASE_URL=$apiBaseUrl"
        ) $mobileRoot
    } finally {
        if ($serverProcess -and -not $serverProcess.HasExited) {
            Stop-Process -Id $serverProcess.Id -Force
        }
    }
}

function Set-GradleMirrors {
    Write-Step "Configuring Gradle mirrors"

    $gradleDir = Join-Path $env:USERPROFILE '.gradle'
    $initPath = Join-Path $gradleDir 'init.gradle'
    New-Item -ItemType Directory -Force -Path $gradleDir | Out-Null

    $initContent = @'
allprojects {
    buildscript.repositories {
        maven { url = uri('https://maven.aliyun.com/repository/google') }
        maven { url = uri('https://maven.aliyun.com/repository/public') }
    }
}
'@

    if ((Test-Path $initPath) -and -not ((Get-Content -Raw $initPath) -match 'maven\.aliyun\.com/repository/google')) {
        Copy-Item $initPath "$initPath.bak" -Force
        Write-Warning "Existing Gradle init script was backed up to $initPath.bak."
    }
    Set-Content -Path $initPath -Value $initContent -Encoding ascii

    $androidBuildFile = Join-Path $ProjectRoot 'mobile\android\build.gradle.kts'
    if (Test-Path $androidBuildFile) {
        $content = Get-Content -Raw $androidBuildFile
        if ($content -notmatch 'maven\.aliyun\.com/repository/google') {
            $repoBlock = @'
allprojects {
    repositories {
        maven("https://maven.aliyun.com/repository/google")
        maven("https://maven.aliyun.com/repository/public")
        google()
        mavenCentral()
    }
}
'@
            if ($content -match 'allprojects\s*\{\s*\}') {
                $content = [regex]::Replace($content, 'allprojects\s*\{\s*\}', [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $repoBlock }, 1)
            } else {
                $content = $repoBlock + "`r`n" + $content
            }
            Set-Content -Path $androidBuildFile -Value $content -Encoding utf8
        }
    }
}

function Install-ProjectDependencies {
    Write-Step "Installing project dependencies"

    $serverRoot = Join-Path $ProjectRoot 'server'
    if ((Test-Path (Join-Path $serverRoot 'package.json')) -and (Test-Command npm)) {
        $serverNodeModules = Join-Path $serverRoot 'node_modules'
        if ($RunE2e -and (Test-Path $serverNodeModules)) {
            Write-Host "Skipping server npm install because -RunE2e is set and node_modules already exists."
        } elseif (Test-Path (Join-Path $serverRoot 'package-lock.json')) {
            Invoke-External 'npm' @('ci') $serverRoot
        } else {
            Invoke-External 'npm' @('install') $serverRoot
        }
    }

    $mobileRoot = Join-Path $ProjectRoot 'mobile'
    if (Test-Path (Join-Path $mobileRoot 'pubspec.yaml')) {
        Invoke-External (Join-Path $FlutterRoot 'bin\flutter.bat') @('pub', 'get') $mobileRoot
    }
}

function Test-Build {
    if ($SkipBuild) {
        Write-Host "Skipping final build because -SkipBuild was set."
        return
    }

    Write-Step "Running final Flutter checks and debug APK build"
    $mobileRoot = Join-Path $ProjectRoot 'mobile'
    Invoke-External (Join-Path $FlutterRoot 'bin\flutter.bat') @('doctor', '-v') $mobileRoot
    Invoke-External (Join-Path $FlutterRoot 'bin\flutter.bat') @('test') $mobileRoot
    Invoke-External (Join-Path $FlutterRoot 'bin\flutter.bat') @('analyze', '--no-fatal-warnings', '--no-fatal-infos') $mobileRoot
    Invoke-External (Join-Path $FlutterRoot 'bin\flutter.bat') @('build', 'apk', '--debug') $mobileRoot
}

Write-Step "Bootstrapping DeepMusic on Windows"
Write-Host "ProjectRoot=$ProjectRoot"
Write-Host "FlutterRoot=$FlutterRoot"
Write-Host "AndroidSdkRoot=$AndroidSdkRoot"

Install-Jdk17
Set-JavaEnvironment
Install-Flutter
Install-AndroidCommandLineTools
Install-AndroidPackages
Set-GradleMirrors
Install-ProjectDependencies
Test-Build
if ($RunE2e) {
    Invoke-FlutterE2e
}

Write-Step "Bootstrap finished"
Write-Host "APK path: $(Join-Path $ProjectRoot 'mobile\build\app\outputs\flutter-apk\app-debug.apk')"
