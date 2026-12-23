param([string]$OutputPath)
$ErrorActionPreference = 'Stop'
$skillRoot = Split-Path -Parent $PSScriptRoot
$sourcePath = Join-Path $skillRoot 'launcher\EdgeCDPLauncher.cs'
if (-not $OutputPath) { $OutputPath = Join-Path $skillRoot 'launcher\EdgeCDPLauncher.exe' }
$compilers = @(
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'),
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
)
$compiler = $compilers | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
if (-not $compiler) { throw '.NET Framework 4.x C# compiler not found. Install .NET Framework 4.x to build this optional launcher.' }
& $compiler /nologo /target:winexe /platform:anycpu /optimize+ /reference:System.Windows.Forms.dll (('/out:{0}' -f $OutputPath)) $sourcePath
if ($LASTEXITCODE -ne 0) { throw 'Launcher compilation failed.' }
Get-Item -LiteralPath $OutputPath | Select-Object FullName, Length
