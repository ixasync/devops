<#
.SYNOPSIS
    Retrieves key system and hardware specifications relevant to developers.
.DESCRIPTION
    Collects current user, OS build, CPU architecture & caches, memory type/speed,
    and GPU details using CIM instances.
#>

# 1. User and Operating System Environment
$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem

$userInfo = [PSCustomObject]@{
    "Current User" = "$env:USERDOMAIN\$env:USERNAME"
    "Hostname"     = $env:COMPUTERNAME
    "OS Edition"   = "$($os.Caption) ($($os.OSArchitecture))"
    "OS Version"   = "$($os.Version) (Build $($os.BuildNumber))"
    "Last Boot"    = $os.LastBootUpTime.ToString("yyyy-MM-dd HH:mm:ss")
}

# 2. CPU Model and Core Parameters
$cpus = Get-CimInstance Win32_Processor
$cpuList = foreach ($cpu in $cpus) {
    [PSCustomObject]@{
        "CPU Model"      = $cpu.Name.Trim()
        "Architecture"   = switch ($cpu.Architecture) { 0 {"x86"} 9 {"x64"} 12 {"ARM64"} default {"Other"} }
        "Physical Cores" = $cpu.NumberOfCores
        "Logical Cores"  = $cpu.NumberOfLogicalProcessors
        "Base Clock"     = "$($cpu.MaxClockSpeed) MHz"
        "L2 Cache"       = "$([math]::Round($cpu.L2CacheSize / 1024, 2)) MB"
        "L3 Cache"       = "$([math]::Round($cpu.L3CacheSize / 1024, 2)) MB"
        "Virtualization" = $cpu.VirtualizationFirmwareEnabled
    }
}

# 3. Memory Type, Speed, and Capacity
$memSticks = Get-CimInstance Win32_PhysicalMemory
$totalMemGB = [math]::Round(($memSticks | Measure-Object -Property Capacity -Sum).Sum / 1GB, 2)

# SMBIOSMemoryType lookup dictionary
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
    # Handle 32-bit WMI integer overflow for GPUs with more than 4GB VRAM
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

Write-Host "================ [2. CPU Specifications] ===================" -ForegroundColor Cyan
$cpuList | Format-List

Write-Host "================ [3. Memory Config (Total: $totalMemGB GB)] ================" -ForegroundColor Cyan
$memDetails | Format-Table -AutoSize

Write-Host "================ [4. GPU Information] ======================" -ForegroundColor Cyan
$gpuList | Format-Table -AutoSize
