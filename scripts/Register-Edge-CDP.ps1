[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$SkillRoot,
    [switch]$UpdateExisting,
    [switch]$IndependentProcess,
    [ValidateRange(5, 120)][int]$TimeoutSeconds = 30
)
$ErrorActionPreference = 'Stop'
if (-not $SkillRoot) { $SkillRoot = Split-Path -Parent $PSScriptRoot }
$SkillRoot = (Resolve-Path -LiteralPath $SkillRoot).ProviderPath

# A separate Windows process can see the desktop user's real HKCU when a command
# host provides a private registry view. This does not elevate privileges.
if ($IndependentProcess) {
    & (Join-Path $PSScriptRoot 'Invoke-EdgeCDP-Independent.ps1') -Operation Register `
        -SkillRoot $SkillRoot -UpdateExisting:$UpdateExisting `
        -PreviewOnly:$WhatIfPreference -TimeoutSeconds $TimeoutSeconds
    return
}

$launcherExe = Join-Path $SkillRoot 'launcher\EdgeCDPLauncher.exe'
if (-not (Test-Path -LiteralPath $launcherExe -PathType Leaf)) {
    throw "Compile or install the EdgeCDP launcher before registration: $launcherExe"
}
$candidates = foreach ($base in @(${env:ProgramFiles(x86)}, $env:ProgramFiles, $env:LOCALAPPDATA)) {
    if ($base) { Join-Path $base 'Microsoft\Edge\Application\msedge.exe' }
}
$EdgePath = $candidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
if (-not $EdgePath -or -not (Test-Path -LiteralPath $EdgePath -PathType Leaf)) {
    throw 'Microsoft Edge was not found in the standard installation locations. Install Microsoft Edge before registering this launcher.'
}
$EdgePath = (Resolve-Path -LiteralPath $EdgePath).ProviderPath
$appKey = 'Software\Clients\StartMenuInternet\EdgeCDP'
$progIdKey = 'Software\Classes\EdgeCDP.URL'
$exeKey = 'Software\Classes\Applications\EdgeCDPLauncher.exe'
$appPathKey = 'Software\Microsoft\Windows\CurrentVersion\App Paths\EdgeCDPLauncher.exe'
$shortcutPath = Join-Path ([Environment]::GetFolderPath('Programs')) 'EdgeCDP.lnk'
$baseCommand = '"' + $launcherExe + '"'
$urlCommand = $baseCommand + ' "%1"'
$icon = '"' + $EdgePath + '",0'
$description = 'Microsoft Edge with a separate persistent profile and local CDP on port 9222.'
$existingItems = @()
foreach ($subkey in @($appKey, $progIdKey, $exeKey, $appPathKey)) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($subkey)
    if ($key) { $key.Dispose(); $existingItems += ('HKCU\' + $subkey) }
}
$registeredApps = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\RegisteredApplications')
if ($registeredApps) {
    try {
        if ($registeredApps.GetValueNames() -contains 'EdgeCDP') {
            $existingItems += 'HKCU\Software\RegisteredApplications : EdgeCDP'
        }
    } finally { $registeredApps.Dispose() }
}
if (Test-Path -LiteralPath $shortcutPath) { $existingItems += $shortcutPath }
if ($existingItems.Count -and -not $UpdateExisting) {
    throw ('EdgeCDP registration already exists. Review Get-EdgeCDP-Registration.ps1 in the same process mode, then use -UpdateExisting if appropriate. Existing items: ' + ($existingItems -join '; '))
}

$result = [ordered]@{
    UserSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    SkillRoot = $SkillRoot
    LauncherPath = $launcherExe
    EdgePath = $EdgePath
    Command = $urlCommand
    ShortcutPath = $shortcutPath
    ExistingItems = $existingItems
    UpdateExisting = [bool]$UpdateExisting
    Protocols = @('http', 'https')
    DefaultsChanged = $false
    Applied = $false
}
if (-not $PSCmdlet.ShouldProcess('current-user EdgeCDP application registration and Start Menu shortcut', 'Register HTTP/HTTPS candidate; leave UserChoice unchanged')) {
    [pscustomobject]$result
    return
}

function Write-RegistryString([string]$Subkey, [string]$Name, [string]$Value) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($Subkey)
    try { $key.SetValue($Name, $Value, [Microsoft.Win32.RegistryValueKind]::String) }
    finally { $key.Dispose() }
}
Write-RegistryString $appKey '' 'EdgeCDP'
Write-RegistryString "$appKey\DefaultIcon" '' $icon
Write-RegistryString "$appKey\shell\open\command" '' $baseCommand
Write-RegistryString "$appKey\Capabilities" 'ApplicationName' 'EdgeCDP'
Write-RegistryString "$appKey\Capabilities" 'ApplicationDescription' $description
Write-RegistryString "$appKey\Capabilities" 'ApplicationIcon' $icon
Write-RegistryString "$appKey\Capabilities\Startmenu" 'StartMenuInternet' 'EdgeCDP'
Write-RegistryString "$appKey\Capabilities\URLAssociations" 'http' 'EdgeCDP.URL'
Write-RegistryString "$appKey\Capabilities\URLAssociations" 'https' 'EdgeCDP.URL'
Write-RegistryString $progIdKey '' 'EdgeCDP URL'
Write-RegistryString $progIdKey 'URL Protocol' ''
Write-RegistryString "$progIdKey\Application" 'ApplicationName' 'EdgeCDP'
Write-RegistryString "$progIdKey\Application" 'ApplicationDescription' $description
Write-RegistryString "$progIdKey\Application" 'ApplicationCompany' 'Local EdgeCDP'
Write-RegistryString "$progIdKey\Application" 'ApplicationIcon' $icon
Write-RegistryString "$progIdKey\DefaultIcon" '' $icon
Write-RegistryString "$progIdKey\shell\open\command" '' $urlCommand
Write-RegistryString $exeKey 'FriendlyAppName' 'EdgeCDP'
Write-RegistryString "$exeKey\DefaultIcon" '' $icon
Write-RegistryString "$exeKey\shell\open\command" '' $urlCommand
Write-RegistryString $appPathKey '' $launcherExe
Write-RegistryString 'Software\RegisteredApplications' 'EdgeCDP' "$appKey\Capabilities"
# Let Windows derive the shortcut's actual app identity instead of retaining
# the unbound AUMID used by an earlier version of this registration.
foreach ($subkey in @($progIdKey, "$progIdKey\Application", $exeKey)) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($subkey, $true)
    try { $key.DeleteValue('AppUserModelId', $false) } finally { $key.Dispose() }
}
$wsh = New-Object -ComObject WScript.Shell
try {
    $shortcut = $wsh.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $launcherExe
    $shortcut.WorkingDirectory = Split-Path -Parent $launcherExe
    $shortcut.Description = $description
    $shortcut.IconLocation = $EdgePath + ',0'
    $shortcut.Save()
} finally {
    if ($shortcut) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shortcut) }
    [void][Runtime.InteropServices.Marshal]::ReleaseComObject($wsh)
}
if (-not ('EdgeCdpRegistrationNotify' -as [type])) {
    Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class EdgeCdpRegistrationNotify { [DllImport("shell32.dll")] public static extern void SHChangeNotify(uint eventId, uint flags, IntPtr item1, IntPtr item2); }'
}
[EdgeCdpRegistrationNotify]::SHChangeNotify(0x08000000, 0x1000, [IntPtr]::Zero, [IntPtr]::Zero)
$verification = & (Join-Path $PSScriptRoot 'Get-EdgeCDP-Registration.ps1')
$verifiedCommand = $verification.Registration | Where-Object { $_.Key -eq ('HKCU\' + $progIdKey + '\shell\open\command') }
if ($verification.RegisteredApplication -ne "$appKey\Capabilities" -or
    $verifiedCommand.Values.'(Default)' -ne $urlCommand -or
    $verification.Shortcut.TargetPath -ne $launcherExe -or
    @($verification.Protocols | Where-Object { $_.RegisteredEdgeCdpProgId -ne 'EdgeCDP.URL' }).Count) {
    throw 'Registration writes finished, but read-back verification failed. Inspect Get-EdgeCDP-Registration.ps1 before retrying.'
}
$result.Applied = $true
$result.Verification = $verification
[pscustomobject]$result
Write-Verbose 'Select EdgeCDP for HTTP and HTTPS in Windows Settings > Apps > Default apps. Registration alone does not change browser defaults.'
