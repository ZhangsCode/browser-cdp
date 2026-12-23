[CmdletBinding()]
param(
    [switch]$IndependentProcess,
    [ValidateRange(5, 120)][int]$TimeoutSeconds = 30
)
$ErrorActionPreference = 'Stop'
if ($IndependentProcess) {
    & (Join-Path $PSScriptRoot 'Invoke-EdgeCDP-Independent.ps1') -Operation Inspect -TimeoutSeconds $TimeoutSeconds
    return
}
function Read-RegistryValue([Microsoft.Win32.RegistryKey]$Hive, [string]$Subkey, [string]$Name = '') {
    $key = $Hive.OpenSubKey($Subkey)
    if ($key) {
        try { return $key.GetValue($Name) } finally { $key.Dispose() }
    }
    return $null
}
if (-not ('EdgeCdpAssociationReader' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class EdgeCdpAssociationReader {
    [DllImport("shlwapi.dll", CharSet=CharSet.Unicode)]
    private static extern uint AssocQueryString(uint flags, uint str, string assoc,
        string extra, StringBuilder output, ref uint count);
    public static string Command(string protocol) {
        uint size = 0;
        AssocQueryString(0x1000, 1, protocol, "open", null, ref size);
        if (size == 0 || size > 65536) return null;
        StringBuilder buffer = new StringBuilder((int)size);
        uint result = AssocQueryString(0x1000, 1, protocol, "open", buffer, ref size);
        return result == 0 ? buffer.ToString() : null;
    }
}
'@
}
$hkcu = [Microsoft.Win32.Registry]::CurrentUser
$appKey = 'Software\Clients\StartMenuInternet\EdgeCDP'
$registrationKeys = @(
    $appKey,
    'Software\Classes\EdgeCDP.URL',
    'Software\Classes\Applications\EdgeCDPLauncher.exe',
    'Software\Microsoft\Windows\CurrentVersion\App Paths\EdgeCDPLauncher.exe'
)
$registration = foreach ($root in $registrationKeys) {
    $pending = New-Object 'System.Collections.Generic.Queue[string]'
    $pending.Enqueue($root)
    while ($pending.Count) {
        $path = $pending.Dequeue()
        $key = $hkcu.OpenSubKey($path)
        if (-not $key) { continue }
        try {
            $values = [ordered]@{}
            foreach ($name in $key.GetValueNames()) {
                $label = if ($name) { $name } else { '(Default)' }
                $values[$label] = $key.GetValue($name)
            }
            [pscustomobject]@{ Key = ('HKCU\' + $path); Values = [pscustomobject]$values }
            foreach ($child in $key.GetSubKeyNames()) { $pending.Enqueue($path + '\' + $child) }
        } finally { $key.Dispose() }
    }
}
$protocols = foreach ($protocol in @('http', 'https')) {
    $choice = 'Software\Microsoft\Windows\Shell\Associations\UrlAssociations\' + $protocol + '\UserChoice'
    [pscustomobject]@{
        Protocol = $protocol
        UserChoiceProgId = Read-RegistryValue $hkcu $choice 'ProgId'
        EffectiveCommand = [EdgeCdpAssociationReader]::Command($protocol)
        RegisteredEdgeCdpProgId = Read-RegistryValue $hkcu "$appKey\Capabilities\URLAssociations" $protocol
    }
}
$shortcutPath = Join-Path ([Environment]::GetFolderPath('Programs')) 'EdgeCDP.lnk'
$shortcutInfo = [ordered]@{ Path = $shortcutPath; Exists = (Test-Path -LiteralPath $shortcutPath -PathType Leaf); TargetPath = $null }
if ($shortcutInfo.Exists) {
    $wsh = New-Object -ComObject WScript.Shell
    try {
        $shortcut = $wsh.CreateShortcut($shortcutPath)
        $shortcutInfo.TargetPath = $shortcut.TargetPath
    } finally {
        if ($shortcut) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shortcut) }
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($wsh)
    }
}
[pscustomobject]@{
    UserSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    ProcessId = $PID
    RegisteredApplication = Read-RegistryValue $hkcu 'Software\RegisteredApplications' 'EdgeCDP'
    Registration = @($registration)
    Protocols = @($protocols)
    Shortcut = [pscustomobject]$shortcutInfo
}
