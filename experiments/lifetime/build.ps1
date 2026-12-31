# From x64 Developer PowerShell with MSVC. Produce local artifacts only.
param(
    [Parameter(Mandatory)][string]$IncludeDirectory,
    [Parameter(Mandatory)][string]$OutputDirectory
)
$ErrorActionPreference = 'Stop'
$include = (Resolve-Path -LiteralPath $IncludeDirectory).Path
$header = Join-Path $include 'vise.h'
$expected = 'A96CF45392614E90FC44005FBBC2453C31EA88122A07DC6971668966783614F2'
if ((Get-FileHash -LiteralPath $header -Algorithm SHA256).Hash -ne $expected) {
    throw 'Expected the unmodified LF header from VISE v1.2.0 sdk/include/vise.h'
}
if (Test-Path -LiteralPath $OutputDirectory) { throw 'Use a new output directory' }
$compiler = (Get-Command cl.exe -CommandType Application).Source
$dest = New-Item -ItemType Directory -Path $OutputDirectory
$flags = @('/nologo','/std:c++20','/MT','/W4','/WX','/O2','/EHsc',"/I$include")
Push-Location -LiteralPath $dest.FullName
try {
    & $compiler @flags "$PSScriptRoot/../../tests/ped_generation.cpp" '/Fe:check.exe'
    if ($LASTEXITCODE) { throw 'Native test build failed' }
    & (Join-Path $dest.FullName 'check.exe')
    if ($LASTEXITCODE) { throw 'Native tests failed' }
    & $compiler @flags '/LD' "$PSScriptRoot/ped_generation.cpp" '/Fe:KukuGeneration.asi'
    if ($LASTEXITCODE) { throw 'Plugin build failed' }
    Get-FileHash -LiteralPath (Join-Path $dest.FullName 'KukuGeneration.asi')
    & $compiler @flags '/DKUKU_OBJECT_READER' "$PSScriptRoot/../../tests/ped_generation.cpp" '/Fe:check-object.exe'
    if ($LASTEXITCODE) { throw 'Object test build failed' }
    & (Join-Path $dest.FullName 'check-object.exe')
    if ($LASTEXITCODE) { throw 'Object tests failed' }
    & $compiler @flags '/DKUKU_OBJECT_READER' '/LD' "$PSScriptRoot/ped_generation.cpp" '/Fe:KukuObjectGeneration.asi'
    if ($LASTEXITCODE) { throw 'Object reader build failed' }
    Get-FileHash -LiteralPath (Join-Path $dest.FullName 'KukuObjectGeneration.asi')
    & $compiler @flags "$PSScriptRoot/../../tests/reader_startup.cpp" '/Fe:check-startup.exe'
    if ($LASTEXITCODE) { throw 'Startup test build failed' }
    & (Join-Path $dest.FullName 'check-startup.exe')
    if ($LASTEXITCODE) { throw 'Startup test failed' }
} finally {
    Pop-Location
}
