$ErrorActionPreference = "Stop"

$ConfigDir   = Join-Path $HOME ".llamafactory"
$PointerFile = Join-Path $ConfigDir "install.txt"
$CliExe      = ""
$IsInstalled = $false

# 1. Check if install.txt exists and points to a valid LLaMA-Factory environment
if (Test-Path $PointerFile) {
    $SavedPath = (Get-Content $PointerFile -Raw).Trim()
    if ($SavedPath) {
        $CandidateExe = Join-Path $SavedPath ".venv\Scripts\llamafactory-cli.exe"
        if (Test-Path $CandidateExe) {
            $IsInstalled = $true
            $CliExe = $CandidateExe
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
    git clone --depth 1 https://github.com $InstallDir

    Write-Host "[2/4] Creating clean Python 3.11 virtual environment..." -ForegroundColor Green
    uv venv $VenvDir --python 3.11
    $env:VIRTUAL_ENV = $VenvDir
    $env:PATH = "$VenvDir\Scripts;$env:PATH"

    Write-Host "[3/4] Installing PyTorch with CUDA 12.8 (RTX 50-series support)..." -ForegroundColor Green
    uv pip install torch torchvision torchaudio --index-url https://pytorch.org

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
    $CliExe = Join-Path $VenvDir "Scripts\llamafactory-cli.exe"
    Write-Host "`nInstallation complete! Path saved to: $PointerFile`n" -ForegroundColor Cyan
}

# 3. Inject virtual environment PATH and forward all CLI arguments (defaults to webui)
$VenvScripts = Split-Path -Parent $CliExe
$env:VIRTUAL_ENV = Split-Path -Parent $VenvScripts
$env:PATH = "$VenvScripts;$env:PATH"

if ($args.Count -eq 0) {
    & $CliExe webui
} else {
    & $CliExe @args
}
