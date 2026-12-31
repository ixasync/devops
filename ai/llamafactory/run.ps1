$ErrorActionPreference = "Stop"

$ConfigDir   = Join-Path $HOME ".llamafactory"
$PointerFile = Join-Path $ConfigDir "install.txt"
$PythonExe   = ""
$IsInstalled = $false

# 1. Check if install.txt exists and points to a valid LLaMA-Factory environment
if (Test-Path $PointerFile) {
    $SavedPath = (Get-Content $PointerFile -Raw).Trim()
    if ($SavedPath) {
        $CandidatePy = Join-Path $SavedPath ".venv\Scripts\python.exe"
        if (Test-Path $CandidatePy) {
            $IsInstalled = $true
            $PythonExe = $CandidatePy
        }
    }
}

# 2. If not installed or invalid, prompt to shallow-clone and install in current directory
if (-not $IsInstalled) {
    $CurrentDir = (Get-Location).Path
    $InstallDir = Join-Path $CurrentDir "LlamaFactory"
    $VenvDir    = Join-Path $InstallDir ".venv"

    Write-Host "[!] Valid LLaMA-Factory installation not found." -ForegroundColor Yellow
    $Confirm = Read-Host "Shallow-clone and install into current directory ($InstallDir)? [Y/n]"
    if ($Confirm -ne "" -and $Confirm -notmatch "^[Yy]$") {
        Write-Host "Installation canceled." -ForegroundColor Gray
        exit 0
    }

    Write-Host "`n[1/4] Shallow-cloning LLaMA-Factory repository..." -ForegroundColor Green
    if (Test-Path $InstallDir) { Remove-Item -Recurse -Force $InstallDir }
    $RepoUrl = "https://github.com" + "hiyouga/LLaMA-Factory.git"
    git clone --depth 1 $RepoUrl $InstallDir

    Write-Host "[2/4] Creating clean Python 3.11 virtual environment..." -ForegroundColor Green
    uv venv $VenvDir --python 3.11
    $env:VIRTUAL_ENV = $VenvDir
    $env:PATH = "$VenvDir\Scripts;$env:PATH"

    Write-Host "[3/4] Auto-detecting GPU CUDA version and installing PyTorch..." -ForegroundColor Green
    $CudaTag = "cpu"
    if (Get-Command "nvidia-smi" -ErrorAction SilentlyContinue) {
        $SmiOut = nvidia-smi | Out-String
        if ($SmiOut -match "CUDA Version:\s*(\d+)\.(\d+)") {
            $CudaVer = [double]"$($Matches[1]).$($Matches[2])"
            if ($CudaVer -ge 12.8) { $CudaTag = "cu128" }
            elseif ($CudaVer -ge 12.6) { $CudaTag = "cu126" }
            elseif ($CudaVer -ge 12.4) { $CudaTag = "cu124" }
            elseif ($CudaVer -ge 12.1) { $CudaTag = "cu121" }
            else { $CudaTag = "cu118" }
        }
    }
    $TorchIndex = "https://pytorch.org" + $CudaTag
    Write-Host " -> Matched PyTorch backend: $CudaTag ($TorchIndex)" -ForegroundColor Cyan
    uv pip install torch torchvision torchaudio --index-url $TorchIndex

    Write-Host "[4/4] Installing core dependencies and pinning compatible versions..." -ForegroundColor Green
    Push-Location $InstallDir
    try {
        uv pip install -e ".[metrics,bitsandbytes,qwen]"
        uv pip install `
            "transformers==4.57.6" `
            "huggingface-hub==0.36.2" `
            "gradio==4.44.1" `
            "pydantic==2.10.6" `
            "bitsandbytes>=0.45.3"
    } finally {
        Pop-Location
    }

    # Save installation directory path to pointer file
    New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null
    Set-Content -Path $PointerFile -Value $InstallDir -Encoding UTF8
    $PythonExe = Join-Path $VenvDir "Scripts\python.exe"
    Write-Host "`nInstallation complete! Path saved to: $PointerFile`n" -ForegroundColor Cyan
}

# 3. Inject virtual environment PATH and forward all CLI arguments via python -m llamafactory.cli
$VenvScripts = Split-Path -Parent $PythonExe
$env:VIRTUAL_ENV = Split-Path -Parent $VenvScripts
$env:PATH = "$VenvScripts;$env:PATH"

if ($args.Count -eq 0) {
    & $PythonExe -m llamafactory.cli webui
} else {
    & $PythonExe -m llamafactory.cli @args
}
