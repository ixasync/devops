#!/usr/bin/env bash
# ==============================================================================
# Synopsis: Retrieves key system, hardware, and core AI acceleration specs.
# Support:  macOS (BSD userland) and Linux (GNU userland)
# ==============================================================================

OS_TYPE=$(uname -s)

# Color definitions for terminal output
CYAN='\033[0;36m'
NC='\033[0m'

clear

# 1. User and Operating System Environment
echo -e "${CYAN}================ [1. User & OS Environment] ================${NC}"
CURRENT_USER=$(whoami)
HOSTNAME=$(hostname)
ARCH=$(uname -m)

if [ "$OS_TYPE" = "Darwin" ]; then
    OS_NAME=$(sw_vers -productName)
    OS_VER=$(sw_vers -productVersion)
    BUILD_VER=$(sw_vers -buildVersion)
    KERNEL_VER=$(uname -r)
    BOOT_SEC=$(sysctl -n kern.boottime 2>/dev/null | awk -F'[ ,=]' '{print $5}' | tr -dc '0-9')
    if [ -n "$BOOT_SEC" ]; then
        BOOT_TIME=$(date -r "$BOOT_SEC" "+%Y-%m-%d %H:%M:%S" 2>/dev/null)
    else
        BOOT_TIME="Unknown"
    fi
    
    echo "Current User : $CURRENT_USER"
    echo "Hostname     : $HOSTNAME"
    echo "OS Edition   : $OS_NAME $OS_VER (Build $BUILD_VER)"
    echo "Kernel / Arch: Darwin $KERNEL_VER ($ARCH)"
    echo "Last Boot    : $BOOT_TIME"
elif [ "$OS_TYPE" = "Linux" ]; then
    OS_PRETTY=$(grep -E '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d'"' -f2)
    [ -z "$OS_PRETTY" ] && OS_PRETTY="Linux"
    KERNEL_VER=$(uname -r)
    BOOT_TIME=$(uptime -s 2>/dev/null || who -b | awk '{print $3" "$4}')
    
    echo "Current User : $CURRENT_USER"
    echo "Hostname     : $HOSTNAME"
    echo "OS Edition   : $OS_PRETTY"
    echo "Kernel / Arch: $KERNEL_VER ($ARCH)"
    echo "Last Boot    : $BOOT_TIME"
else
    echo "Unsupported OS: $OS_TYPE"
    exit 1
fi
echo ""

# 2. CPU Model, Core Parameters, and Core AI Acceleration
echo -e "${CYAN}================ [2. CPU & AI Acceleration] ================${NC}"
if [ "$OS_TYPE" = "Darwin" ]; then
    CPU_MODEL=$(sysctl -n machdep.cpu.brand_string 2>/dev/null)
    [ -z "$CPU_MODEL" ] && CPU_MODEL="Apple Silicon"
    PHYS_CORES=$(sysctl -n hw.physicalcpu 2>/dev/null | tr -dc '0-9')
    LOG_CORES=$(sysctl -n hw.logicalcpu 2>/dev/null | tr -dc '0-9')
    
    # Sanitize numeric sysctl values before passing to BSD awk via -v
    CPU_FREQ_HZ=$(sysctl -n hw.cpufrequency 2>/dev/null | head -n1 | tr -dc '0-9')
    if [ -n "$CPU_FREQ_HZ" ] && [ "$CPU_FREQ_HZ" -gt 0 ] 2>/dev/null; then
        BASE_CLOCK="$(awk -v freq="$CPU_FREQ_HZ" 'BEGIN {printf "%.2f", freq / 1000000000}') GHz"
    else
        BASE_CLOCK="Dynamic / Apple Silicon"
    fi
    
    L2_CACHE=$(sysctl -n hw.l2cachesize 2>/dev/null | head -n1 | tr -dc '0-9')
    if [ -n "$L2_CACHE" ] && [ "$L2_CACHE" -gt 0 ] 2>/dev/null; then
        L2_STR="$(awk -v val="$L2_CACHE" 'BEGIN {printf "%.2f", val / 1048576}') MB"
    else
        L2_STR="N/A"
    fi

    L3_CACHE=$(sysctl -n hw.l3cachesize 2>/dev/null | head -n1 | tr -dc '0-9')
    if [ -n "$L3_CACHE" ] && [ "$L3_CACHE" -gt 0 ] 2>/dev/null; then
        L3_STR="$(awk -v val="$L3_CACHE" 'BEGIN {printf "%.2f", val / 1048576}') MB"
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

    echo "CPU Model      : $CPU_MODEL"
    echo "Architecture   : $ARCH"
    echo "Physical Cores : ${PHYS_CORES:-Unknown}"
    echo "Logical Cores  : ${LOG_CORES:-Unknown}"
    echo "Base Clock     : $BASE_CLOCK"
    echo "L2 Cache       : $L2_STR"
    echo "L3 Cache       : $L3_STR"
    echo "Virtualization : $VIRT_STR"
    echo "AI Acceleration: ${AI_ISA:-Generic}"
elif [ "$OS_TYPE" = "Linux" ]; then
    CPU_MODEL=$(lscpu | awk -F: '/Model name/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
    SOCKETS=$(lscpu | awk -F: '/Socket\(s\)/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
    CORES_PER_SOCKET=$(lscpu | awk -F: '/Core\(s\) per socket/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
    PHYS_CORES=$((SOCKETS * CORES_PER_SOCKET))
    LOG_CORES=$(nproc)
    MAX_MHZ=$(lscpu | awk -F: '/CPU max MHz/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
    [ -z "$MAX_MHZ" ] && MAX_MHZ=$(lscpu | awk -F: '/CPU MHz/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
    L2_CACHE=$(lscpu | awk -F: '/L2 cache/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
    L3_CACHE=$(lscpu | awk -F: '/L3 cache/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
    VIRT=$(lscpu | awk -F: '/Virtualization/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')

    # Check mainstream AI inference flags only
    FLAGS=$(grep -m1 -E '^(flags|Features)' /proc/cpuinfo | cut -d: -f2)
    AI_ISA=""
    if [[ "$ARCH" == "aarch64" || "$ARCH" == "arm64" ]]; then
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

    echo "CPU Model      : ${CPU_MODEL:-Unknown}"
    echo "Architecture   : $ARCH"
    echo "Physical Cores : ${PHYS_CORES:-Unknown}"
    echo "Logical Cores  : $LOG_CORES"
    echo "Max/Base Clock : ${MAX_MHZ:-N/A} MHz"
    echo "L2 Cache       : ${L2_CACHE:-N/A}"
    echo "L3 Cache       : ${L3_CACHE:-N/A}"
    echo "Virtualization : ${VIRT:-None/Disabled}"
    echo "AI Acceleration: ${AI_ISA:-Generic}"
fi
echo ""

# 3. Memory Type, Speed, and Capacity
echo -e "${CYAN}================ [3. Memory Configuration] =================${NC}"
if [ "$OS_TYPE" = "Darwin" ]; then
    TOTAL_BYTES=$(sysctl -n hw.memsize 2>/dev/null | head -n1 | tr -dc '0-9')
    TOTAL_GB=$(awk -v val="${TOTAL_BYTES:-0}" 'BEGIN {printf "%.2f", val / 1073741824}')
    MEM_INFO=$(system_profiler SPMemoryDataType 2>/dev/null)
    MEM_TYPE=$(echo "$MEM_INFO" | awk -F: '/Type:/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
    MEM_SPEED=$(echo "$MEM_INFO" | awk -F: '/Speed:/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
    MEM_MFR=$(echo "$MEM_INFO" | awk -F: '/Manufacturer:/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')

    echo "Total Capacity : $TOTAL_GB GB"
    echo "Memory Type    : ${MEM_TYPE:-Unified / Onboard}"
    echo "Memory Speed   : ${MEM_SPEED:-N/A}"
    echo "Manufacturer   : ${MEM_MFR:-Apple / Onboard}"
elif [ "$OS_TYPE" = "Linux" ]; then
    TOTAL_KB=$(awk '/MemTotal/ {print $2}' /proc/meminfo)
    TOTAL_GB=$(awk -v val="${TOTAL_KB:-0}" 'BEGIN {printf "%.2f", val / 1048576}')
    echo "Total Capacity : $TOTAL_GB GB"

    if [ "$EUID" -eq 0 ] && command -v dmidecode >/dev/null 2>&1; then
        dmidecode -t memory 2>/dev/null | awk '
            /Memory Device$/ { in_dev=1; size=""; type=""; speed=""; mfr=""; slot="" }
            in_dev && /Size:/ { size=$2" "$3 }
            in_dev && /Type:/ && $2 != "Error" { type=$2 }
            in_dev && /Configured Memory Speed:/ { speed=$4" "$5 }
            in_dev && /Manufacturer:/ { mfr=$2 }
            in_dev && /Locator:/ && !/Bank/ { slot=$2 }
            in_dev && /^$/ {
                if (size != "" && size !~ /No Module/) {
                    printf "  - Slot: %-8s | Size: %-8s | Type: %-6s | Speed: %-10s | Mfr: %s\n", slot, size, type, speed, mfr
                }
                in_dev=0
            }
        '
    else
        echo "Module Details : Run with 'sudo' (requires dmidecode) to inspect DDR type, speed, and slots."
    fi
fi
echo ""

# 4. GPU Information
echo -e "${CYAN}================ [4. GPU Information] ======================${NC}"
if [ "$OS_TYPE" = "Darwin" ]; then
    system_profiler SPDisplaysDataType 2>/dev/null | awk -F: '
        /Chipset Model:/ { gsub(/^[ \t]+/, "", $2); print "GPU Model      : " $2 }
        /Total Number of Cores:/ { gsub(/^[ \t]+/, "", $2); print "GPU Cores      : " $2 }
        /VRAM/ { gsub(/^[ \t]+/, "", $2); print "VRAM           : " $2 }
        /Metal Support:/ { gsub(/^[ \t]+/, "", $2); print "Metal Support  : " $2 }
        /Resolution:/ { gsub(/^[ \t]+/, "", $2); print "Resolution     : " $2 }
    '
elif [ "$OS_TYPE" = "Linux" ]; then
    if command -v lspci >/dev/null 2>&1; then
        lspci | grep -iE 'vga|3d|display' | while read -r line; do
            echo "GPU Device     : $line"
        done
    else
        echo "GPU Device     : lspci not installed (install pciutils)"
    fi

    if command -v nvidia-smi >/dev/null 2>&1; then
        echo "--- NVIDIA GPU Details ---"
