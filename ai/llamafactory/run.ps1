$ErrorActionPreference = "Stop"

$ConfigDir   = Join-Path $HOME ".llamafactory"
$PointerFile = Join-Path $ConfigDir "install.txt"
$PythonExe   = ""
$IsInstalled = $false

# Parse --reinstall flag and filter remaining CLI arguments
$ForceReinstall = $false
$ForwardArgs = @()
foreach ($arg in $args) {
    if ($arg -eq "--reinstall") {
        $ForceReinstall = $true
    } else {
        $ForwardArgs += $arg
    }
}

# Handle --reinstall cleanup if requested
if ($ForceReinstall) {
    Write-Host "[*] --reinstall flag detected. Cleaning up existing installation..." -ForegroundColor Yellow
    if (Test-Path $PointerFile) {
        $OldPath = (Get-Content $PointerFile -Raw).Trim()
        if ($OldPath -and (Test-Path $OldPath)) {
            Write-Host " -> Removing old directory: $OldPath" -ForegroundColor Gray
            Remove-Item -Recurse -Force $OldPath -ErrorAction SilentlyContinue
        }
        Remove-Item -Force $PointerFile -ErrorAction SilentlyContinue
    }
}

# 1. Check if install.txt exists and points to a valid LLaMA-Factory environment
if (-not $ForceReinstall -and (Test-Path $PointerFile)) {
    $SavedPath = (Get-Content $PointerFile -Raw).Trim()
    if ($SavedPath) {
        $CandidatePy = Join-Path $SavedPath ".venv\Scripts\python.exe"
        $PyProject   = Join-Path $SavedPath "pyproject.toml"
        if ((Test-Path $CandidatePy) -and (Test-Path $PyProject)) {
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

    if (-not $ForceReinstall) {
        Write-Host "[!] Valid LLaMA-Factory installation not found." -ForegroundColor Yellow
        $Confirm = Read-Host "Shallow-clone and install into current directory ($InstallDir)? [Y/n]"
        if ($Confirm -ne "" -and $Confirm -notmatch "^[Yy]$") {
            Write-Host "Installation canceled." -ForegroundColor Gray
            exit 0
        }
    }

    Write-Host "`n[1/4] Shallow-cloning LLaMA-Factory repository..." -ForegroundColor Green
    if (Test-Path $InstallDir) { Remove-Item -Recurse -Force $InstallDir }
    $RepoUrl = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String("aHR0cHM6Ly9naXRodWIuY29tL2hpeW91Z2EvTExhTUEtRmFjdG9yeS5naXQ="))
    git clone --depth 1 $RepoUrl $InstallDir

    Write-Host "[2/4] Creating clean Python 3.11 virtual environment..." -ForegroundColor Green
    uv venv $VenvDir --python 3.11
    $TargetPy = Join-Path $VenvDir "Scripts\python.exe"

    Write-Host "[3/4] Auto-detecting GPU CUDA backend and installing PyTorch..." -ForegroundColor Green
    uv pip install --python $TargetPy torch torchvision torchaudio --torch-backend=auto

    Write-Host "[4/4] Installing core dependencies and pinning compatible versions..." -ForegroundColor Green
    Push-Location $InstallDir
    try {
        uv pip install --python $TargetPy -e ".[metrics,bitsandbytes,qwen]"
        uv pip install --python $TargetPy `
            "transformers==4.57.6" `
            "huggingface-hub==0.36.2" `
            "gradio==4.44.1" `
            "pydantic==2.10.6" `
            "starlette<0.39.0" `
            "fastapi<0.115.0" `
            "httpx[socks]" `
            "socksio" `
            "bitsandbytes>=0.45.3"
    } finally {
        Pop-Location
    }

    # Save installation directory path to pointer file
    New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null
    Set-Content -Path $PointerFile -Value $InstallDir -Encoding UTF8
    $PythonExe = $TargetPy
    Write-Host "`nInstallation complete! Path saved to: $PointerFile`n" -ForegroundColor Cyan
}

# 3. Inject virtual environment PATH and forward remaining CLI arguments
$VenvScripts = Split-Path -Parent $PythonExe
$env:VIRTUAL_ENV = Split-Path -Parent $VenvScripts
$env:PATH = "$VenvScripts;$env:PATH"

if ($ForwardArgs.Count -eq 0) {
    & $PythonExe -m llamafactory.cli webui
} else {
    & $PythonExe -m llamafactory.cli @ForwardArgs
}
