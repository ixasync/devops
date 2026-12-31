#!/usr/bin/env bash
# ==============================================================================
# Synopsis: Retrieves key system, hardware, and core AI acceleration specs.
# Support:  macOS (Intel & Apple Silicon) and Linux
# ==============================================================================

OS_TYPE=$(uname -s)
CYAN='\033[0;36m'
NC='\033[0m'

clear

# 1. User and Operating System Environment
printf "${CYAN}================ [1. User & OS Environment] ================${NC}\n"
CURRENT_USER=$(whoami)
HOSTNAME=$(hostname)
ARCH=$(uname -m)

if [ "$OS_TYPE" = "Darwin" ]; then
    OS_NAME=$(sw_vers -productName)
    OS_VER=$(sw_vers -productVersion)
    BUILD_VER=$(sw_vers -buildVersion)
    KERNEL_VER=$(uname -r)
    BOOT_SEC=$(sysctl -n kern.boottime 2>/dev/null | sed -E 's/.*sec = ([0-9]+).*/\1/')
    if [ -n "$BOOT_SEC" ]; then
        BOOT_TIME=$(date -r "$BOOT_SEC" "+%Y-%m-%d %H:%M:%S" 2>/dev/null)
    else
        BOOT_TIME="Unknown"
    fi
    
    printf "Current User : %s\n" "$CURRENT_USER"
    printf "Hostname     : %s\n" "$HOSTNAME"
    printf "OS Edition   : %s %s (Build %s)\n" "$OS_NAME" "$OS_VER" "$BUILD_VER"
    printf "Kernel / Arch: Darwin %s (%s)\n" "$KERNEL_VER" "$ARCH"
    printf "Last Boot    : %s\n" "$BOOT_TIME"
elif [ "$OS_TYPE" = "Linux" ]; then
    OS_PRETTY=$(grep -E '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d'"' -f2)
    [ -z "$OS_PRETTY" ] && OS_PRETTY="Linux"
    KERNEL_VER=$(uname -r)
    BOOT_TIME=$(uptime -s 2>/dev/null || who -b | sed -E 's/.*system boot +//')
    
    printf "Current User : %s\n" "$CURRENT_USER"
    printf "Hostname     : %s\n" "$HOSTNAME"
    printf "OS Edition   : %s\n" "$OS_PRETTY"
    printf "Kernel / Arch: %s (%s)\n" "$KERNEL_VER" "$ARCH"
    printf "Last Boot    : %s\n" "$BOOT_TIME"
else
    printf "Unsupported OS: %s\n" "$OS_TYPE"
    exit 1
fi
printf "\n"

# 2. CPU Model, Core Parameters, and Core AI Acceleration
printf "${CYAN}================ [2. CPU & AI Acceleration] ================${NC}\n"
if [ "$OS_TYPE" = "Darwin" ]; then
    CPU_MODEL=$(sysctl -n machdep.cpu.brand_string 2>/dev/null)
    [ -z "$CPU_MODEL" ] && CPU_MODEL="Apple Silicon"
    PHYS_CORES=$(sysctl -n hw.physicalcpu 2>/dev/null | tr -dc '0-9')
    LOG_CORES=$(sysctl -n hw.logicalcpu 2>/dev/null | tr -dc '0-9')
    
    # Pure shell + bc math without awk
    CPU_FREQ_HZ=$(sysctl -n hw.cpufrequency 2>/dev/null | head -n1 | tr -dc '0-9')
    if [ -n "$CPU_FREQ_HZ" ] && [ "$CPU_FREQ_HZ" -gt 0 ] 2>/dev/null; then
        BASE_CLOCK="$(echo "scale=2; $CPU_FREQ_HZ / 1000000000" | bc) GHz"
    else
        BASE_CLOCK="Dynamic / Apple Silicon"
    fi
    
    L2_CACHE=$(sysctl -n hw.l2cachesize 2>/dev/null | head -n1 | tr -dc '0-9')
    if [ -n "$L2_CACHE" ] && [ "$L2_CACHE" -gt 0 ] 2>/dev/null; then
        L2_STR="$(echo "scale=2; $L2_CACHE / 1048576" | bc) MB"
    else
        L2_STR="N/A"
    fi

    L3_CACHE=$(sysctl -n hw.l3cachesize 2>/dev/null | head -n1 | tr -dc '0-9')
    if [ -n "$L3_CACHE" ] && [ "$L3_CACHE" -gt 0 ] 2>/dev/null; then
        L3_STR="$(echo "scale=2; $L3_CACHE / 1048576" | bc) MB"
    else
        L3_STR="N/A (SLC)"
    fi

    VIRT_SUPPORT=$(sysctl -n kern.hv_support 2>/dev/null | tr -dc '0-9')
    [ "$VIRT_SUPPORT" = "1" ] && VIRT_STR="Enabled" || VIRT_STR="Disabled/N/A"

    # Check mainstream AI inference instruction sets only
    AI_ISA=""
    if [ "$ARCH" = "arm64" ]; then
        [ "$(sysctl -n hw.optional.neon 2>/dev/null)" = "1" ] && AI_ISA="$AI_ISA NEON"
        [ "$(sysctl -n hw.optional.arm.FEAT_DotProd 2>/dev/null)" = "1" ] && AI_ISA="$AI_ISA DotProd"
        [ "$(sysctl -n hw.optional.arm.FEAT_I8MM 2>/dev/null)" = "1" ] && AI_ISA="$AI_ISA I8MM"
        [ "$(sysctl -n hw.optional.arm.FEAT_BF16 2>/dev/null)" = "1" ] && AI_ISA="$AI_ISA BF16"
        [ -n "$(sysctl -n hw.optional.amx_version 2>/dev/null)" ] && AI_ISA="$AI_ISA AMX"
    else
        RAW_FEATURES=$(sysctl -n machdep.cpu.features machdep.cpu.leaf7_features 2>/dev/null)
        echo "$RAW_FEATURES" | grep -qw "AVX2" && AI_ISA="$AI_ISA AVX2"
        echo "$RAW_FEATURES" | grep -qw "FMA" && AI_ISA="$AI_ISA FMA"
        echo "$RAW_FEATURES" | grep -qw "AVX512F" && AI_ISA="$AI_ISA AVX512"
        echo "$RAW_FEATURES" | grep -qw "AVX512VNNI" && AI_ISA="$AI_ISA VNNI"
    fi
    AI_ISA=$(echo "$AI_ISA" | xargs)

    printf "CPU Model      : %s\n" "$CPU_MODEL"
    printf "Architecture   : %s\n" "$ARCH"
    printf "Physical Cores : %s\n" "${PHYS_CORES:-Unknown}"
    printf "Logical Cores  : %s\n" "${LOG_CORES:-Unknown}"
    printf "Base Clock     : %s\n" "$BASE_CLOCK"
    printf "L2 Cache       : %s\n" "$L2_STR"
    printf "L3 Cache       : %s\n" "$L3_STR"
    printf "Virtualization : %s\n" "$VIRT_STR"
    printf "AI Acceleration: %s\n" "${AI_ISA:-Generic}"
elif [ "$OS_TYPE" = "Linux" ]; then
    CPU_MODEL=$(lscpu | grep -m1 'Model name:' | cut -d: -f2 | sed 's/^[ \t]*//')
    SOCKETS=$(lscpu | grep -m1 'Socket(s):' | cut -d: -f2 | tr -dc '0-9')
    CORES_PER_SOCKET=$(lscpu | grep -m1 'Core(s) per socket:' | cut -d: -f2 | tr -dc '0-9')
    PHYS_CORES=$((SOCKETS * CORES_PER_SOCKET))
    LOG_CORES=$(nproc)
    MAX_MHZ=$(lscpu | grep -m1 'CPU max MHz:' | cut -d: -f2 | sed 's/^[ \t]*//')
    [ -z "$MAX_MHZ" ] && MAX_MHZ=$(lscpu | grep -m1 'CPU MHz:' | cut -d: -f2 | sed 's/^[ \t]*//')
    L2_CACHE=$(lscpu | grep -m1 'L2 cache:' | cut -d: -f2 | sed 's/^[ \t]*//')
    L3_CACHE=$(lscpu | grep -m1 'L3 cache:' | cut -d: -f2 | sed 's/^[ \t]*//')
    VIRT=$(lscpu | grep -m1 'Virtualization:' | cut -d: -f2 | sed 's/^[ \t]*//')

    FLAGS=$(grep -m1 -E '^(flags|Features)' /proc/cpuinfo | cut -d: -f2)
    AI_ISA=""
    if [ "$ARCH" = "aarch64" ] || [ "$ARCH" = "arm64" ]; then
        echo "$FLAGS" | grep -qwE "asimd|neon" && AI_ISA="$AI_ISA NEON"
        echo "$FLAGS" | grep -qw "asimddp" && AI_ISA="$AI_ISA DotProd"
        echo "$FLAGS" | grep -qw "i8mm" && AI_ISA="$AI_ISA I8MM"
        echo "$FLAGS" | grep -qw "bf16" && AI_ISA="$AI_ISA BF16"
    else
        echo "$FLAGS" | grep -qw "avx2" && AI_ISA="$AI_ISA AVX2"
        echo "$FLAGS" | grep -qw "fma" && AI_ISA="$AI_ISA FMA"
        echo "$FLAGS" | grep -qw "avx512f" && AI_ISA="$AI_ISA AVX512"
        echo "$FLAGS" | grep -qwE "avx512_vnni|avx_vnni" && AI_ISA="$AI_ISA VNNI"
        echo "$FLAGS" | grep -qw "amx_tile" && AI_ISA="$AI_ISA AMX"
    fi
    AI_ISA=$(echo "$AI_ISA" | xargs)

    printf "CPU Model      : %s\n" "${CPU_MODEL:-Unknown}"
    printf "Architecture   : %s\n" "$ARCH"
    printf "Physical Cores : %s\n" "${PHYS_CORES:-Unknown}"
    printf "Logical Cores  : %s\n" "$LOG_CORES"
    printf "Max/Base Clock : %s MHz\n" "${MAX_MHZ:-N/A}"
    printf "L2 Cache       : %s\n" "${L2_CACHE:-N/A}"
    printf "L3 Cache       : %s\n" "${L3_CACHE:-N/A}"
    printf "Virtualization : %s\n" "${VIRT:-None/Disabled}"
    printf "AI Acceleration: %s\n" "${AI_ISA:-Generic}"
fi
printf "\n"
# 3. Memory Type, Speed, and Capacity
printf "${CYAN}================ [3. Memory Configuration] =================${NC}\n"
if [ "$OS_TYPE" = "Darwin" ]; then
    TOTAL_BYTES=$(sysctl -n hw.memsize 2>/dev/null | head -n1 | tr -dc '0-9')
    TOTAL_GB=$(echo "scale=2; ${TOTAL_BYTES:-0} / 1073741824" | bc)
    MEM_INFO=$(system_profiler SPMemoryDataType 2>/dev/null)
    MEM_TYPE=$(echo "$MEM_INFO" | grep -m1 'Type:' | cut -d: -f2 | sed 's/^[ \t]*//')
    MEM_SPEED=$(echo "$MEM_INFO" | grep -m1 'Speed:' | cut -d: -f2 | sed 's/^[ \t]*//')
    MEM_MFR=$(echo "$MEM_INFO" | grep -m1 'Manufacturer:' | cut -d: -f2 | sed 's/^[ \t]*//')

    printf "Total Capacity : %s GB\n" "$TOTAL_GB"
    printf "Memory Type    : %s\n" "${MEM_TYPE:-Unified / Onboard}"
    printf "Memory Speed   : %s\n" "${MEM_SPEED:-N/A}"
    printf "Manufacturer   : %s\n" "${MEM_MFR:-Apple / Onboard}"
elif [ "$OS_TYPE" = "Linux" ]; then
    TOTAL_KB=$(grep -m1 'MemTotal:' /proc/meminfo | tr -dc '0-9')
    TOTAL_GB=$(echo "scale=2; ${TOTAL_KB:-0} / 1048576" | bc)
    printf "Total Capacity : %s GB\n" "$TOTAL_GB"

    if [ "$(id -u)" -eq 0 ] && command -v dmidecode >/dev/null 2>&1; then
        dmidecode -t memory 2>/dev/null | grep -E 'Size:|Type:|Configured Memory Speed:|Manufacturer:|Locator:'
    else
        printf "Module Details : Run with 'sudo' (requires dmidecode) to inspect DDR type, speed, and slots.\n"
    fi
fi
printf "\n"

# 4. GPU Information
printf "${CYAN}================ [4. GPU Information] ======================${NC}\n"
if [ "$OS_TYPE" = "Darwin" ]; then
    system_profiler SPDisplaysDataType 2>/dev/null | grep -E 'Chipset Model:|Total Number of Cores:|VRAM|Metal Support:|Resolution:' | sed 's/^[ \t]*//'
elif [ "$OS_TYPE" = "Linux" ]; then
    if command -v lspci >/dev/null 2>&1; then
        lspci | grep -iE 'vga|3d|display' | while read -r line; do
            printf "GPU Device     : %s\n" "$line"
        done
    else
        printf "GPU Device     : lspci not installed (install pciutils)\n"
    fi

    if command -v nvidia-smi >/dev/null 2>&1; then
        printf "--- NVIDIA GPU Details ---\n"
        nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader | while IFS=',' read -r name vram driver; do
            printf "Model / VRAM   :%s -%s (Driver:%s)\n" "$name" "$vram" "$driver"
        done
    fi
fi
printf "\n"
