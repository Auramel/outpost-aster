# From a Visual Studio x64 developer prompt with Python 3 and the Windows SDK.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path $root '.tools/tmp/hq8-windows'
New-Item -ItemType Directory -Force -Path $work, "$PSScriptRoot/bin" | Out-Null
$oldTemp = $env:TEMP
$oldTmp = $env:TMP
Push-Location $work
try {
    $env:TEMP = $work
    $env:TMP = $work
    if (!(Test-Path 'venv/Scripts/scons.exe')) {
        python -m venv venv
        if ($LASTEXITCODE) { throw 'Python venv failed' }
        & ./venv/Scripts/python.exe -m pip install --no-cache-dir --disable-pip-version-check scons==4.9.1
        if ($LASTEXITCODE) { throw 'SCons installation failed' }
    }
    if (!(Test-Path 'cpp.tar.gz')) {
        Invoke-WebRequest -Uri 'https://codeload.github.com/godotengine/godot-cpp/tar.gz/refs/tags/godot-4.5-stable' -OutFile 'cpp.tar.gz'
    }
    if ((Get-FileHash 'cpp.tar.gz').Hash -ne 'ac78539c0042554c494ea419549d2de88758d448721aeb0e5d41129aa87e339c') { throw 'godot-cpp checksum mismatch' }
    if (!(Test-Path 'godot-cpp/SConstruct')) {
        New-Item -ItemType Directory -Force -Path 'godot-cpp' | Out-Null
        tar.exe -xzf cpp.tar.gz --strip-components=1 -C godot-cpp
        if ($LASTEXITCODE) { throw 'Extraction failed' }
    }
    Copy-Item "$PSScriptRoot/SConstruct", "$PSScriptRoot/build_profile.json" .
    New-Item -ItemType Directory -Force -Path 'src' | Out-Null
    Copy-Item "$PSScriptRoot/src/*" 'src/' -Recurse -Force
    foreach ($target in 'template_debug','template_release') {
        & ./venv/Scripts/scons.exe -j4 platform=windows arch=x86_64 "target=$target" "build_profile=$work/build_profile.json"
        if ($LASTEXITCODE) { throw "Build failed $target" }
        Copy-Item "bin/libaster.$target.dll" "$PSScriptRoot/bin/"
    }
} finally {
    $env:TEMP = $oldTemp
    $env:TMP = $oldTmp
    Pop-Location
}
