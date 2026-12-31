<#
.SYNOPSIS
    Check or set persistent environment variables visible in Windows Environment Variables dialog.
.EXAMPLE
    .\Set-Env.ps1 LLAMA_CPP_DIR
    # Check if LLAMA_CPP_DIR exists in Machine scope and print its value.
.EXAMPLE
    .\Set-Env.ps1 LLAMA_CPP_DIR "D:\llama.cpp"
    # Create directly if missing; if present, show old/new values and prompt y/n to overwrite.
#>

param (
    [Parameter(Mandatory=$true, Position=0, HelpMessage="Environment variable name")]
    [string]$Name,

    [Parameter(Mandatory=$false, Position=1, HelpMessage="Environment variable value (omit to query only)")]
    [AllowEmptyString()]
    [string]$Value,

    [Parameter(Mandatory=$false, HelpMessage="Scope: Machine (System, default) or User")]
    [ValidateSet("Machine", "User")]
    [string]$Scope = "Machine"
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

# Broadcast WM_SETTINGCHANGE so Windows shells/dialogs can pick up updates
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

# Resolve target registry key used by the Windows System Properties dialog
$RegPath = if ($Scope -eq "Machine") {
    "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment"
} else {
    "HKCU:\Environment"
}

# Read current persistent value from registry
$RegItem = Get-ItemProperty -Path $RegPath -Name $Name -ErrorAction SilentlyContinue
$Exists = ($null -ne $RegItem)
$OldValue = if ($Exists) { $RegItem.$Name } else { $null }

# Mode 1: Name only -> check and display
if (-not $PSBoundParameters.ContainsKey('Value')) {
    if ($Exists) {
        Write-Host "[$Scope] $Name exists: $OldValue" -ForegroundColor Green
    } else {
        Write-Host "[$Scope] $Name does not exist." -ForegroundColor Yellow
    }
    exit 0
}

# Mode 2: Name + Value -> create or confirm overwrite
if ($Scope -eq "Machine") {
    Assert-Admin
}

if ($Exists) {
    Write-Host "[$Scope] $Name already exists." -ForegroundColor Yellow
    Write-Host "  Old value: $OldValue" -ForegroundColor Red
    Write-Host "  New value: $Value" -ForegroundColor Green
    $Confirm = Read-Host "Overwrite? (y/n)"
    if ($Confirm -notin @('y', 'Y')) {
        Write-Host "Cancelled." -ForegroundColor Gray
        exit 0
    }
}

# Use ExpandString when value references %VAR%, otherwise String
$RegKind = if ($Value -match '%[^%]+%') { "ExpandString" } else { "String" }

if ($Exists) {
    Set-ItemProperty -Path $RegPath -Name $Name -Value $Value -Type $RegKind
} else {
    New-ItemProperty -Path $RegPath -Name $Name -Value $Value -PropertyType $RegKind | Out-Null
}

# Update current PowerShell session and notify Windows
Set-Item -Path "Env:\$Name" -Value $Value
Broadcast-EnvChange

Write-Host "Saved [$Scope] $Name ($RegKind)." -ForegroundColor Green
