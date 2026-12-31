$ErrorActionPreference = "Stop"

$ConfigDir   = Join-Path $HOME ".llamafactory"
$PointerFile = Join-Path $ConfigDir "install.txt"
$PythonExe   = ""
$IsInstalled = $false

# 1. Parse --reinstall flag and filter remaining CLI arguments
$ForceReinstall = $false
$ForwardArgs = @()
foreach ($arg in $args) {
    if ($arg -eq "--reinstall") {
        $ForceReinstall = $true
    } else {
        $ForwardArgs += $arg
    }
}

# 2. Handle --reinstall cleanup if requested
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

# 3. Check if install.txt exists and points to a valid LLaMA-Factory environment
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

# 4. If not installed or invalid, prompt to shallow-clone and install in current directory
if (-not $IsInstalled) {
    foreach ($tool in @("git", "uv")) {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            Write-Error "Required tool '$tool' is not installed or not in PATH."
            exit 1
        }
    }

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
    
    $RepoHost = "https://github.com"
    $RepoUrl  = "$RepoHost/hiyouga/LlamaFactory.git"
    git clone --depth 1 $RepoUrl $InstallDir
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path (Join-Path $InstallDir "pyproject.toml"))) {
        Write-Host "`n[!] Failed to clone repository (GitHub connection reset or network error)." -ForegroundColor Red
        Write-Host "    Please ensure your proxy is enabled (e.g. run 'proxy') and try again." -ForegroundColor Yellow
        if (Test-Path $InstallDir) { Remove-Item -Recurse -Force $InstallDir -ErrorAction SilentlyContinue }
        exit 1
    }

    Write-Host "[2/4] Creating clean Python 3.11 virtual environment..." -ForegroundColor Green
    uv venv $VenvDir --python 3.11
    if ($LASTEXITCODE -ne 0) { throw "Failed to create virtual environment." }
    $TargetPy = Join-Path $VenvDir "Scripts\python.exe"

    Write-Host "[3/4] Auto-detecting GPU CUDA backend and installing PyTorch..." -ForegroundColor Green
    uv pip install --link-mode=copy --python $TargetPy torch torchvision torchaudio --torch-backend=auto
    if ($LASTEXITCODE -ne 0) { throw "Failed to install PyTorch." }

    Write-Host "[4/4] Installing core dependencies and pinning compatible versions..." -ForegroundColor Green
    Push-Location $InstallDir
    try {
        uv pip install --link-mode=copy --python $TargetPy -e ".[metrics,bitsandbytes,qwen]"
        if ($LASTEXITCODE -ne 0) { throw "Failed to install LLaMA-Factory core package." }

        uv pip install --link-mode=copy --python $TargetPy `
            "transformers==4.57.6" `
            "huggingface-hub==0.36.2" `
            "gradio==4.44.1" `
            "pydantic==2.10.6" `
            "starlette<0.39.0" `
            "fastapi<0.115.0" `
            "httpx[socks]" `
            "socksio" `
            "bitsandbytes>=0.45.3"
        if ($LASTEXITCODE -ne 0) { throw "Failed to install pinned dependencies." }
    } finally {
        Pop-Location
    }

    # Save installation directory path to pointer file (UTF-8 without BOM)
    New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null
    [System.IO.File]::WriteAllText($PointerFile, $InstallDir, (New-Object System.Text.UTF8Encoding($false)))
    $PythonExe = $TargetPy
    Write-Host "`nInstallation complete! Path saved to: $PointerFile`n" -ForegroundColor Cyan
}

# 5. Inject virtual environment PATH and forward remaining CLI arguments
$VenvScripts = Split-Path -Parent $PythonExe
$env:VIRTUAL_ENV = Split-Path -Parent $VenvScripts
$env:PATH = "$VenvScripts;$env:PATH"

if ($ForwardArgs.Count -eq 0) {
    & $PythonExe -m llamafactory.cli webui
} else {
    & $PythonExe -m llamafactory.cli @ForwardArgs
}
