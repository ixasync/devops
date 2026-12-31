<#
.SYNOPSIS
    Convert a Hugging Face model to GGUF format using LLAMA_CPP_DIR, with optional quantization.

.EXAMPLE
    .\hf2gguf.ps1
    .\hf2gguf.ps1 -QuantType "Q4_K_M" -CleanTemp
#>

param (
    [Parameter(Mandatory = $false, Position = 0)]
    [string]$ModelDir = ".",

    [Parameter(Mandatory = $false)]
    [string]$QuantType = "",

    [Parameter(Mandatory = $false)]
    [ValidateSet("f32", "f16", "bf16", "q8_0")]
    [string]$OutType = "f16",

    [Parameter(Mandatory = $false)]
    [string]$PythonExe = "",

    [Parameter(Mandatory = $false)]
    [switch]$CleanTemp
)

# 1. Check LLAMA_CPP_DIR and convert_hf_to_gguf.py
$LlamaCppDir = $env:LLAMA_CPP_DIR
$ConvertScript = if ($LlamaCppDir) { Join-Path $LlamaCppDir "convert_hf_to_gguf.py" } else { "" }

if ([string]::IsNullOrWhiteSpace($LlamaCppDir) -or -not (Test-Path $ConvertScript)) {
    Write-Host "LLAMA_CPP_DIR is not set or convert_hf_to_gguf.py is missing." -ForegroundColor Red
    Write-Host "`nSetup commands (e.g., D:\llama.cpp):" -ForegroundColor Yellow
    Write-Host '  git clone --depth 1 https://github.com D:\llama.cpp' -ForegroundColor Cyan
    Write-Host '  [Environment]::SetEnvironmentVariable("LLAMA_CPP_DIR", "D:\llama.cpp", "User")' -ForegroundColor Cyan
    Write-Host '  $env:LLAMA_CPP_DIR = "D:\llama.cpp"' -ForegroundColor Cyan
    Write-Host '  uv venv --python 3.12 D:\llama.cpp\.venv' -ForegroundColor Cyan
    Write-Host '  uv pip install --python D:\llama.cpp\.venv -r D:\llama.cpp\requirements.txt' -ForegroundColor Cyan
    exit 1
}

# Resolve Python executable (prefer $LLAMA_CPP_DIR\.venv\Scripts\python.exe if not specified)
if ([string]::IsNullOrWhiteSpace($PythonExe)) {
    $VenvPython = Join-Path $LlamaCppDir ".venv\Scripts\python.exe"
    $PythonExe = if (Test-Path $VenvPython) { $VenvPython } else { "python" }
}

# 2. Check prebuild/ directory for llama-quantize.exe
$PrebuildDir = Join-Path $LlamaCppDir "prebuild"
$QuantExe = Join-Path $PrebuildDir "llama-quantize.exe"

if (-not (Test-Path $QuantExe)) {
    Write-Host "Prebuilt binaries not found at: $PrebuildDir" -ForegroundColor Red
    Write-Host "`nPlease download the Windows prebuilt zip (e.g., llama-*-bin-win-cpu-x64.zip) from:" -ForegroundColor Yellow
    Write-Host "  https://github.com" -ForegroundColor Cyan
    Write-Host "And extract it into: $PrebuildDir" -ForegroundColor Yellow
    exit 1
}

# 3. Check target directory, LoRA adapter, and .safetensors files
if (-not (Test-Path $ModelDir -PathType Container)) {
    Write-Error "Model directory not found: $ModelDir"
    exit 1
}

$ModelItem = Get-Item $ModelDir

# Reject unmerged LoRA adapters
if (Test-Path (Join-Path $ModelItem.FullName "adapter_config.json")) {
    Write-Host "Detected LoRA adapter (adapter_config.json found) in: $($ModelItem.FullName)" -ForegroundColor Red
    Write-Host "Please merge the LoRA weights with the base model first before converting to GGUF." -ForegroundColor Yellow
    exit 1
}

if (-not (Get-ChildItem -Path $ModelItem.FullName -Filter "*.safetensors" -File)) {
    Write-Host "No .safetensors files found in: $($ModelItem.FullName)" -ForegroundColor Red
    exit 1
}

# 4. Convert HF -> GGUF
$OutputDir = $ModelItem.Parent.FullName
$BaseGguf = Join-Path $OutputDir "$($ModelItem.Name)-$($OutType.ToUpper()).gguf"

Write-Host ">>> [1/2] Converting to $OutType GGUF (using $PythonExe)..." -ForegroundColor Cyan
& $PythonExe $ConvertScript $ModelItem.FullName --outfile $BaseGguf --outtype $OutType
if ($LASTEXITCODE -ne 0) {
    Write-Host "`nConversion failed. Create a uv venv if dependencies are missing:" -ForegroundColor Yellow
    Write-Host "  uv venv --python 3.12 `"$LlamaCppDir\.venv`"" -ForegroundColor Cyan
    Write-Host "  uv pip install --python `"$LlamaCppDir\.venv`" -r `"$LlamaCppDir\requirements.txt`"" -ForegroundColor Cyan
    exit $LASTEXITCODE
}

# 5. Quantize GGUF (optional)
if (-not [string]::IsNullOrWhiteSpace($QuantType)) {
    $QuantType = $QuantType.ToUpper()
    $QuantGguf = Join-Path $OutputDir "$($ModelItem.Name)-$QuantType.gguf"

    Write-Host ">>> [2/2] Quantizing to $QuantType..." -ForegroundColor Cyan
    & $QuantExe $BaseGguf $QuantGguf $QuantType
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    if ($CleanTemp -and ($BaseGguf -ne $QuantGguf)) {
        Remove-Item $BaseGguf -Force
    }
    Write-Host ">>> Done: $QuantGguf" -ForegroundColor Green
} else {
    Write-Host ">>> Done: $BaseGguf" -ForegroundColor Green
}
