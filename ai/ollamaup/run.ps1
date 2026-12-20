# 设置控制台输出编码为 UTF-8，避免中文乱码
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$modelfilePath = "./Modelfile"

# 1. 检查当前目录下是否存在 Modelfile
if (-not (Test-Path -Path $modelfilePath)) {
    Write-Host "错误: 当前目录下未找到 Modelfile 文件！" -ForegroundColor Red
    exit 1
}

# 2. 逐行读取 Modelfile，匹配第一个 FROM 指令
$modelName = $null
$lines = Get-Content -Path $modelfilePath -Encoding UTF8

foreach ($line in $lines) {
    # 忽略大小写匹配以 FROM 开头的行，并提取后面的路径（自动去除可能存在的双引号或单引号）
    if ($line -match '^\s*FROM\s+["'']?([^"'']+)["'']?') {
        $fromValue = $matches[1].Trim()
        
        # 提取纯文件名（去掉前面的路径，如 ./models/ 等）
        $fileName = Split-Path -Path $fromValue -Leaf
        
        # 去除 .gguf 或 .guff 后缀（忽略大小写）
        $modelName = $fileName -replace '\.(gguf|guff)$', ''
        break
    }
}

# 3. 校验是否成功提取到模型名称
if ([string]::IsNullOrWhiteSpace($modelName)) {
    Write-Host "错误: 无法从 Modelfile 中解析出有效的文件名，请检查 FROM 行格式是否正确。" -ForegroundColor Red
    exit 1
}

# 4. 清理模型名称中 Ollama 不支持的特殊字符（如果有的话，保留字母、数字、下划线、点、横杠）
# 如果你的文件名包含大写字母，Ollama 通常会自动转为小写
Write-Host "成功解析模型名称: $modelName" -ForegroundColor Cyan
Write-Host "正在执行命令: ollama create $modelName -f ./Modelfile" -ForegroundColor Green

# 5. 执行 Ollama 创建命令
ollama create $modelName -f ./Modelfile
