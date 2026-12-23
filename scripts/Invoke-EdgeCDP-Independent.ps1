[CmdletBinding(DefaultParameterSetName = 'Parent')]
param(
    [Parameter(Mandatory = $true, ParameterSetName = 'Parent')]
    [ValidateSet('Register', 'Inspect')][string]$Operation,
    [Parameter(ParameterSetName = 'Parent')][string]$SkillRoot,
    [Parameter(ParameterSetName = 'Parent')][switch]$UpdateExisting,
    [Parameter(ParameterSetName = 'Parent')][switch]$PreviewOnly,
    [Parameter(ParameterSetName = 'Parent')][ValidateRange(5, 120)][int]$TimeoutSeconds = 30,
    [Parameter(Mandatory = $true, ParameterSetName = 'Child')][string]$RequestFile
)
$ErrorActionPreference = 'Stop'
if (-not $SkillRoot) { $SkillRoot = Split-Path -Parent $PSScriptRoot }
# -PreviewOnly controls the child registration. Its temporary request/result
# files must still be written even when the caller has -WhatIf in scope.
$WhatIfPreference = $false

if ($PSCmdlet.ParameterSetName -eq 'Child') {
    $resultPath = Join-Path (Split-Path -Parent $RequestFile) 'result.json'
    $errorPath = Join-Path (Split-Path -Parent $RequestFile) 'error.txt'
    try {
        $request = Get-Content -LiteralPath $RequestFile -Raw | ConvertFrom-Json
        if ($request.Operation -eq 'Inspect') {
            $data = & (Join-Path $PSScriptRoot 'Get-EdgeCDP-Registration.ps1')
        } elseif ($request.Operation -eq 'Register') {
            $arguments = @{ SkillRoot = [string]$request.SkillRoot; UpdateExisting = [bool]$request.UpdateExisting; WhatIf = [bool]$request.PreviewOnly }
            $data = & (Join-Path $PSScriptRoot 'Register-Edge-CDP.ps1') @arguments
        } else { throw 'Unsupported EdgeCDP helper operation.' }
        $response = @{ Success = $true; Data = $data }
    } catch {
        $failure = $_.Exception.Message
        Set-Content -LiteralPath $errorPath -Value $failure -Encoding UTF8
        $response = @{ Success = $false; Error = $failure }
    }
    $temporaryPath = $resultPath + '.tmp'
    $response | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $temporaryPath -Encoding UTF8
    Move-Item -LiteralPath $temporaryPath -Destination $resultPath
    if (-not $response.Success) { exit 1 }
    return
}

# Do not use an execution-policy override or elevation. If local policy blocks
# the worker script, the caller receives a timeout with its diagnostic location.
$nativePowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $nativePowerShell = Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
}
if (-not (Test-Path -LiteralPath $nativePowerShell -PathType Leaf)) { throw 'Native Windows PowerShell was not found.' }
$runDirectory = Join-Path ([IO.Path]::GetTempPath()) ('EdgeCDP-registration-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $runDirectory)
$requestPath = Join-Path $runDirectory 'request.json'
$resultPath = Join-Path $runDirectory 'result.json'
$errorPath = Join-Path $runDirectory 'error.txt'
@{
    Operation = $Operation
    SkillRoot = $SkillRoot
    UpdateExisting = [bool]$UpdateExisting
    PreviewOnly = [bool]$PreviewOnly
} | ConvertTo-Json | Set-Content -LiteralPath $requestPath -Encoding UTF8
$workerScript = Join-Path $PSScriptRoot 'Invoke-EdgeCDP-Independent.ps1'
if ($workerScript.Contains('"') -or $requestPath.Contains('"')) { throw 'Unexpected quote in a helper path.' }
$commandLine = '"' + $nativePowerShell + '" -NoLogo -NoProfile -NonInteractive -File "' + $workerScript + '" -RequestFile "' + $requestPath + '"'
$startup = New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{ ShowWindow = [uint16]0 }
try {
    $created = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
        CommandLine = $commandLine
        ProcessStartupInformation = $startup
    }
} catch {
    Set-Content -LiteralPath $errorPath -Value $_.Exception.Message -Encoding UTF8
    throw "Could not create an independent EdgeCDP process: $($_.Exception.Message) Error file: $errorPath"
}
if ($created.ReturnValue -ne 0) {
    $failure = "Windows refused the independent process (Win32_Process.Create returned $($created.ReturnValue))."
    Set-Content -LiteralPath $errorPath -Value $failure -Encoding UTF8
    throw "$failure Error file: $errorPath"
}
$deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
while (-not (Test-Path -LiteralPath $resultPath -PathType Leaf)) {
    if ([DateTime]::UtcNow -ge $deadline) {
        $failure = "Independent process $($created.ProcessId) did not return a result within $TimeoutSeconds seconds. Do not assume registration succeeded or blindly retry. Run the read-only Get-EdgeCDP-Registration.ps1 -IndependentProcess check. Inspect execution policy or process restrictions if it also fails."
        Set-Content -LiteralPath $errorPath -Value $failure -Encoding UTF8
        throw "$failure Error file: $errorPath"
    }
    Start-Sleep -Milliseconds 200
}
$response = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json
if (-not $response.Success) { throw "Independent EdgeCDP operation failed: $($response.Error) Error file: $errorPath" }
Write-Verbose "Independent process $($created.ProcessId) completed. Result: $resultPath"
$response.Data
