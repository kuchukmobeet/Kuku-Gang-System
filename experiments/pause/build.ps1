# Run in an x64 MSVC developer shell. Nothing is installed in the game.
param([Parameter(Mandatory)][string]$OutputDirectory,[string]$IncludeDirectory)
$ErrorActionPreference='Stop'
if(Test-Path -LiteralPath $OutputDirectory){throw 'Use a fresh directory'}
$dest=New-Item -ItemType Directory -Path $OutputDirectory
Push-Location -LiteralPath $dest.FullName
try {
    foreach($name in 'verify','watch'){
        & cl.exe /nologo /W4 /WX /EHsc /std:c++20 /O2 /MT (Join-Path $PSScriptRoot "$name.cpp")
        if($LASTEXITCODE){throw 'Compile failed'}
        if($name -eq 'verify'){
            & .\verify.exe
            if($LASTEXITCODE){throw 'Synthetic tests failed'}
        }
    }
    if($IncludeDirectory){
        $header=Join-Path $IncludeDirectory 'vise.h'
        if((Get-FileHash -LiteralPath $header).Hash -ne 'A96CF45392614E90FC44005FBBC2453C31EA88122A07DC6971668966783614F2'){
            throw 'Expected the pinned VISE 1.2.0 LF header'
        }
        & cl.exe /nologo /W4 /WX /EHsc /std:c++20 /O2 /MT /LD "/I$IncludeDirectory" (Join-Path $PSScriptRoot 'plugin.cpp') /Fe:KukuPause.asi
        if($LASTEXITCODE){throw 'Plugin build failed'}
    }
} finally {Pop-Location}
