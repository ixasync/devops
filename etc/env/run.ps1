<#
.SYNOPSIS
    Check or set persistent Windows environment variables.
.EXAMPLE
    .\run.ps1 JAVA_HOME
    # Checks both User and Machine scopes and prints the value with a [User] or [Machine] prefix.
.EXAMPLE
    .\run.ps1 JAVA_HOME "C:\Program Files\Java\jdk-21"
    # Sets User environment variable by default (prompts y/n if it already exists in User scope).
.EXAMPLE
    .\run.ps1 JAVA_HOME "C:\Program Files\Java\jdk-21" -System
    # Sets Machine (System) environment variable (requires Admin).
#>

param (
    [Parameter(Mandatory=$true, Position=0, HelpMessage="Environment variable name")]
    [string]$Name,

    [Parameter(Mandatory=$false, Position=1, HelpMessage="Environment variable value (omit to query only)")]
    [AllowEmptyString()]
    [string]$Value,

    [Parameter(Mandatory=$false, HelpMessage="Target System (Machine) scope instead of default User scope")]
    [Alias("s")]
    [switch]$System,

    [Parameter(Mandatory=$false, HelpMessage="Explicit scope: User (default) or Machine")]
    [ValidateSet("User", "Machine")]
    [string]$Scope = "User"
)

# Ensure current shell runs as Administrator when modifying Machine-level variables
function Assert-Admin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]$identity
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Error "Administrator privileges are required to modify Machine-level environment variables."
        exit 1
    }
}

# Broadcast WM_SETTINGCHANGE so Windows shells/dialogs pick up updates
function Broadcast-EnvChange {
    if (-not ("Win32.NativeMethods" -as [type])) {
        Add-Type -Namespace Win32 -Name NativeMethods -MemberDefinition @"
            [System.Runtime.InteropServices.DllImport("user32.dll", SetLastError = true, CharSet = System.Runtime.InteropServices.CharSet.Auto)]
            public static extern System.IntPtr SendMessageTimeout(
                System.IntPtr hWnd,
                uint Msg,
                System.UIntPtr wParam,
                string lParam,
                uint fuFlags,
                uint uTimeout,
                out System.UIntPtr lpdwResult
            );
"@
    }
    $HWND_BROADCAST = [IntPtr]0xffff
    $WM_SETTINGCHANGE = 0x001A
    $SMTO_ABORTIFHUNG = 0x0002
    $result = [UIntPtr]::Zero
    [Win32.NativeMethods]::SendMessageTimeout($HWND_BROADCAST, $WM_SETTINGCHANGE, [UIntPtr]::Zero, "Environment", $SMTO_ABORTIFHUNG, 5000, [ref]$result) | Out-Null
}

# Helper to read persistent value directly from Windows registry
function Get-PersistentEnv {
    param([string]$VarName, [string]$VarScope)
    $regPath = if ($VarScope -eq "Machine") {
        "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment"
    } else {
        "HKCU:\Environment"
    }
    $item = Get-ItemProperty -Path $regPath -Name $VarName -ErrorAction SilentlyContinue
    if ($null -ne $item) {
        return [PSCustomObject]@{
            Exists  = $true
            Value   = $item.$VarName
            RegPath = $regPath
        }
    }
    return [PSCustomObject]@{
        Exists  = $false
        Value   = $null
        RegPath = $regPath
    }
}

# ==========================================
# Mode 1: Name only -> Check both User & Machine
# ==========================================
if (-not $PSBoundParameters.ContainsKey('Value')) {
    $UserEnv    = Get-PersistentEnv -VarName $Name -VarScope "User"
    $MachineEnv = Get-PersistentEnv -VarName $Name -VarScope "Machine"
    $found = $false

    if ($UserEnv.Exists) {
        Write-Host "[User] $($UserEnv.Value)" -ForegroundColor Cyan
        $found = $true
    }
    if ($MachineEnv.Exists) {
        Write-Host "[Machine] $($MachineEnv.Value)" -ForegroundColor Cyan
        $found = $true
    }

    if (-not $found) {
        Write-Host "$Name does not exist." -ForegroundColor Yellow
    }
    exit 0
}

# ==========================================
# Mode 2: Name + Value -> Set (Default: User)
# ==========================================
$TargetScope = if ($System) { "Machine" } else { $Scope }

if ($TargetScope -eq "Machine") {
    Assert-Admin
}

$TargetInfo = Get-PersistentEnv -VarName $Name -VarScope $TargetScope

if ($TargetInfo.Exists) {
    Write-Host "[$TargetScope] $Name already exists." -ForegroundColor Yellow
    Write-Host "  Old value: $($TargetInfo.Value)" -ForegroundColor Red
    Write-Host "  New value: $Value" -ForegroundColor Green

    $Confirm = Read-Host "Overwrite? (y/n)"
    if ($Confirm -notin @('y', 'Y')) {
        Write-Host "Cancelled. No changes were made." -ForegroundColor Gray
        exit 0
    }
}

# Use ExpandString when value references %VAR%, otherwise String
$RegKind = if ($Value -match '%[^%]+%') { "ExpandString" } else { "String" }

if ($TargetInfo.Exists) {
    Set-ItemProperty -Path $TargetInfo.RegPath -Name $Name -Value $Value -Type $RegKind
} else {
    New-ItemProperty -Path $TargetInfo.RegPath -Name $Name -Value $Value -PropertyType $RegKind | Out-Null
}

# Update current PowerShell session and notify Windows
Set-Item -Path "Env:\$Name" -Value $Value
Broadcast-EnvChange

Write-Host "Saved [$TargetScope] $Name = $Value" -ForegroundColor Green
