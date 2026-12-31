<#
.SYNOPSIS
    Check, set, or delete persistent Windows environment variables.
.EXAMPLE
    .\run.ps1 -h
    .\run.ps1 --help
.EXAMPLE
    .\run.ps1 JAVA_HOME
    # Checks User and Machine scopes and prints values with [User] or [Machine] prefix.
.EXAMPLE
    .\run.ps1 JAVA_HOME "C:\Program Files\Java\jdk-21"
    # Sets User environment variable (prompts y/n to overwrite if it already exists).
.EXAMPLE
    .\run.ps1 JAVA_HOME "C:\Program Files\Java\jdk-21" -s
    # Sets System (Machine) environment variable (requires Admin).
.EXAMPLE
    .\run.ps1 JAVA_HOME -d
    # Deletes User environment variable (prompts y/n to confirm).
.EXAMPLE
    .\run.ps1 JAVA_HOME -d -s
    # Deletes System (Machine) environment variable (requires Admin, prompts y/n to confirm).
#>

param (
    [Parameter(Mandatory=$false, Position=0)]
    [string]$Name,

    [Parameter(Mandatory=$false, Position=1)]
    [AllowEmptyString()]
    [string]$Value,

    [Parameter(Mandatory=$false)]
    [switch]$s,

    [Parameter(Mandatory=$false)]
    [switch]$d,

    [Parameter(Mandatory=$false)]
    [switch]$h,

    [Parameter(ValueFromRemainingArguments=$true)]
    [string[]]$RemainingArgs
)

function Show-Help {
    Write-Host @"
Usage:
  zfr etc env <Name> [Value] [Options]

Modes:
  Query   : zfr etc env <Name>               Check User & Machine scopes and print values
  Set     : zfr etc env <Name> <Value>       Set variable (defaults to User; prompts y/n to overwrite)
  Delete  : zfr etc env <Name> -d            Delete variable (defaults to User; prompts y/n to confirm)

Options:
  -s          Target System (Machine) scope instead of User (requires Admin)
  -d          Delete the specified environment variable
  -h, --help  Show this help message

Examples:
  zfr etc env JAVA_HOME
  zfr etc env JAVA_HOME "C:\Program Files\Java\jdk-21"
  zfr etc env JAVA_HOME "C:\Program Files\Java\jdk-21" -s
  zfr etc env JAVA_HOME -d
  zfr etc env JAVA_HOME -d -s
"@ -ForegroundColor Cyan
}

# Handle -h, --help, or empty arguments
if ($h -or ($RemainingArgs -contains "--help") -or ($Name -in @("-h", "--help", "/?")) -or [string]::IsNullOrWhiteSpace($Name)) {
    Show-Help
    exit 0
}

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

$TargetScope = if ($s) { "Machine" } else { "User" }

# ==========================================
# Mode 1: Delete (-d)
# ==========================================
if ($d) {
    if ($TargetScope -eq "Machine") {
        Assert-Admin
    }

    $TargetInfo = Get-PersistentEnv -VarName $Name -VarScope $TargetScope
    if (-not $TargetInfo.Exists) {
        Write-Host "[$TargetScope] $Name does not exist." -ForegroundColor Yellow
        exit 0
    }

    Write-Host "[$TargetScope] Preparing to delete $Name :" -ForegroundColor Yellow
    Write-Host "  Current value: $($TargetInfo.Value)" -ForegroundColor Red

    $Confirm = Read-Host "Confirm deletion? (y/n)"
    if ($Confirm -notin @('y', 'Y')) {
        Write-Host "Cancelled. No changes were made." -ForegroundColor Gray
        exit 0
    }

    Remove-ItemProperty -Path $TargetInfo.RegPath -Name $Name
    Remove-Item -Path "Env:\$Name" -ErrorAction SilentlyContinue
    Broadcast-EnvChange

    Write-Host "Deleted [$TargetScope] $Name." -ForegroundColor Green
    exit 0
}

# ==========================================
# Mode 2: Name only -> Check both User & Machine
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
# Mode 3: Name + Value -> Set (Default: User)
# ==========================================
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
