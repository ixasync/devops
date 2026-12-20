[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$modelfilePath = "./Modelfile"

if (-not (Test-Path -Path $modelfilePath)) {
    Write-Host "Error: Modelfile not found in current directory!" -ForegroundColor Red
    exit 1
}

$modelName = $null
$lines = Get-Content -Path $modelfilePath -Encoding UTF8

foreach ($line in $lines) {
    if ($line -match '^\s*FROM\s+(.+)$') {
        $fromValue = $matches[1].Trim().Trim('"').Trim("'")
        $fileName = Split-Path -Path $fromValue -Leaf
        $modelName = $fileName -replace '\.(gguf|guff)$', ''
        break
    }
}

if ([string]::IsNullOrWhiteSpace($modelName)) {
    Write-Host "Error: Could not parse model name from FROM line." -ForegroundColor Red
    exit 1
}

Write-Host "Parsed model name: $modelName" -ForegroundColor Cyan
Write-Host "Running: ollama create $modelName -f ./Modelfile" -ForegroundColor Green

ollama create $modelName -f ./Modelfile
