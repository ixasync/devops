<#
.SYNOPSIS
    Retrieves key system, hardware, and core AI acceleration specs for developers.
.DESCRIPTION
    Collects current user, OS build, CPU architecture, caches, mainstream AI/ML 
    instruction sets, memory type/speed, and GPU details.
#>

# Helper C# class to query Windows native CPU feature flags via kernel32
$cpuFeatureCode = @"
using System;
using System.Runtime.InteropServices;

public class CpuFeatureHelper {
    [DllImport("kernel32.dll")]
    public static extern bool IsProcessorFeaturePresent(uint ProcessorFeature);

    // Windows Processor Feature Constants
    public const uint PF_AVX_INSTRUCTIONS_AVAILABLE     = 39;
    public const uint PF_AVX2_INSTRUCTIONS_AVAILABLE    = 40;
    public const uint PF_AVX512F_INSTRUCTIONS_AVAILABLE = 41;
    public const uint PF_ARM_NEON_INSTRUCTIONS_AVAILABLE = 19;
    public const uint PF_ARM_V82_DP_INSTRUCTIONS_AVAILABLE = 43;
}
"@
Add-Type -TypeDefinition $cpuFeatureCode -ErrorAction SilentlyContinue

# Detect mainstream AI inference instruction sets
function Get-CoreAiIsa {
    param([int]$ArchCode)
    $isaList = @()

    if ($ArchCode -eq 12) {
        # ARM64 (Windows on ARM)
        if ([CpuFeatureHelper]::IsProcessorFeaturePresent([CpuFeatureHelper]::PF_ARM_NEON_INSTRUCTIONS_AVAILABLE)) { $isaList += "NEON" }
        if ([CpuFeatureHelper]::IsProcessorFeaturePresent([CpuFeatureHelper]::PF_ARM_V82_DP_INSTRUCTIONS_AVAILABLE)) { $isaList += "DotProd" }
        
        # Check .NET hardware intrinsics if running on PowerShell 7+
        $armBase = "System.Runtime.Intrinsics.Arm" -as [type]
        if ([type]::GetType("System.Runtime.Intrinsics.Arm.ArmBase")) {
            if ([System.Runtime.Intrinsics.Arm.Dp]::IsSupported -and ($isaList -notcontains "DotProd")) { $isaList += "DotProd" }
        }
    } else {
        # x86 / x64
        if ([CpuFeatureHelper]::IsProcessorFeaturePresent([CpuFeatureHelper]::PF_AVX2_INSTRUCTIONS_AVAILABLE)) { $isaList += "AVX2" }
        
        # Check FMA and AVX512-VNNI via .NET Intrinsics (PS 7+) or infer FMA on Haswell+ AVX2
        $fmaType = [type]::GetType("System.Runtime.Intrinsics.X86.Fma")
        if ($fmaType) {
            if ([System.Runtime.Intrinsics.X86.Fma]::IsSupported) { $isaList += "FMA" }
        } elseif ($isaList -contains "AVX2") {
            # Virtually all x64 CPUs with AVX2 also support FMA3
            $isaList += "FMA"
        }

        if ([CpuFeatureHelper]::IsProcessorFeaturePresent([CpuFeatureHelper]::PF_AVX512F_INSTRUCTIONS_AVAILABLE)) { $isaList += "AVX512" }

        $vnniType = [type]::GetType("System.Runtime.Intrinsics.X86.Avx512VnnI")
        if ($vnniType -and [System.Runtime.Intrinsics.X86.Avx512VnnI]::IsSupported) { $isaList += "VNNI" }
    }

    if ($isaList.Count -gt 0) {
        return ($isaList -join " ")
    } else {
        return "Generic"
    }
}

# 1. User and Operating System Environment
$os = Get-CimInstance Win32_OperatingSystem
$userInfo = [PSCustomObject]@{
    "Current User" = "$env:USERDOMAIN\$env:USERNAME"
    "Hostname"     = $env:COMPUTERNAME
    "OS Edition"   = "$($os.Caption) ($($os.OSArchitecture))"
    "OS Version"   = "$($os.Version) (Build $($os.BuildNumber))"
    "Last Boot"    = $os.LastBootUpTime.ToString("yyyy-MM-dd HH:mm:ss")
}

# 2. CPU Model, Core Parameters, and Core AI Acceleration
$cpus = Get-CimInstance Win32_Processor
$cpuList = foreach ($cpu in $cpus) {
    $archStr = switch ($cpu.Architecture) { 0 {"x86"} 9 {"x64"} 12 {"ARM64"} default {"Other"} }
    $aiAccel = Get-CoreAiIsa -ArchCode $cpu.Architecture

    [PSCustomObject]@{
        "CPU Model"       = $cpu.Name.Trim()
        "Architecture"    = $archStr
        "Physical Cores"  = $cpu.NumberOfCores
        "Logical Cores"   = $cpu.NumberOfLogicalProcessors
        "Base Clock"      = "$($cpu.MaxClockSpeed) MHz"
        "L2 Cache"        = "$([math]::Round($cpu.L2CacheSize / 1024, 2)) MB"
        "L3 Cache"        = "$([math]::Round($cpu.L3CacheSize / 1024, 2)) MB"
        "Virtualization"  = $cpu.VirtualizationFirmwareEnabled
        "AI Acceleration" = $aiAccel
    }
}

# 3. Memory Type, Speed, and Capacity
$memSticks = Get-CimInstance Win32_PhysicalMemory
$totalMemGB = [math]::Round(($memSticks | Measure-Object -Property Capacity -Sum).Sum / 1GB, 2)

$memTypeMap = @{
    20 = "DDR"; 21 = "DDR2"; 24 = "DDR3"; 26 = "DDR4"; 34 = "DDR5"
}

$memDetails = foreach ($stick in $memSticks) {
    $type = if ($memTypeMap.ContainsKey([int]$stick.SMBIOSMemoryType)) {
        $memTypeMap[[int]$stick.SMBIOSMemoryType]
    } else {
        "Unknown/Onboard ($($stick.SMBIOSMemoryType))"
    }
    [PSCustomObject]@{
        "Slot"         = $stick.DeviceLocator
        "Capacity(GB)" = [math]::Round($stick.Capacity / 1GB, 2)
        "Type"         = $type
        "Speed(MHz)"   = $stick.ConfiguredClockSpeed
        "Manufacturer" = $stick.Manufacturer.Trim()
    }
}

# 4. GPU Information
$gpus = Get-CimInstance Win32_VideoController
$gpuList = foreach ($gpu in $gpus) {
    $vramGB = if ($gpu.AdapterRAM -gt 0) {
        "$([math]::Round($gpu.AdapterRAM / 1GB, 2)) GB (WMI)"
    } else {
        "> 4GB or Shared"
    }
    [PSCustomObject]@{
        "GPU Model"      = $gpu.Name
        "VRAM"           = $vramGB
        "Driver Version" = $gpu.DriverVersion
        "Resolution"     = if ($gpu.CurrentHorizontalResolution) { 
            "$($gpu.CurrentHorizontalResolution)x$($gpu.CurrentVerticalResolution) @ $($gpu.CurrentRefreshRate)Hz" 
        } else { 
            "Inactive / Headless" 
        }
    }
}

# ================= Formatted Output =================
Clear-Host
Write-Host "================ [1. User & OS Environment] ================" -ForegroundColor Cyan
$userInfo | Format-List

Write-Host "================ [2. CPU & AI Acceleration] ================" -ForegroundColor Cyan
$cpuList | Format-List

Write-Host "================ [3. Memory Config (Total: $totalMemGB GB)] ================" -ForegroundColor Cyan
$memDetails | Format-Table -AutoSize

Write-Host "================ [4. GPU Information] ======================" -ForegroundColor Cyan
$gpuList | Format-Table -AutoSize
