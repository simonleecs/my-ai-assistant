# ============================================================
# Simon's AI Assistant - PowerShell CLI (Claude Sonnet 5.5)
#
# 用法:
#   .\ai.ps1 "帮我写 Terraform 部署 AKS"
#   .\ai.ps1 -f error.log "分析这个错误"
#   aws ec2 describe-instances | .\ai.ps1 "找出所有异常实例"
#   az vm list | .\ai.ps1 "列出所有 VM 和状态"
#
# 安装方法 (只需一次):
#   [Environment]::SetEnvironmentVariable("CLAUDE_API_KEY","sk-ant-你的key","User")
# ============================================================

param(
    [Parameter(ValueFromRemainingArguments=$true)]
    [string[]]$Question,
    [Alias("f")][string]$File = ""
)

# ── API 设置 ──────────────────────────────────────────────────
$API_KEY = if ($env:CLAUDE_API_KEY) { $env:CLAUDE_API_KEY } else { "" }
$API_URL = "https://api.anthropic.com/v1/messages"
$MODEL   = "claude-sonnet-5-5"

# ── 检查 API Key ──────────────────────────────────────────────
if (-not $API_KEY) {
    Write-Host ""
    Write-Host "❌ 未设置 Claude API Key！" -ForegroundColor Red
    Write-Host ""
    Write-Host "请运行以下命令设置（只需一次）：" -ForegroundColor Yellow
    Write-Host '  [Environment]::SetEnvironmentVariable("CLAUDE_API_KEY","sk-ant-你的key","User")' -ForegroundColor Cyan
    Write-Host ""
    Write-Host "申请 API Key: https://console.anthropic.com/settings/keys" -ForegroundColor Green
    Write-Host ""
    exit 1
}

# ── 读取管道输入 ───────────────────────────────────────────────
$PipeInput = ""
if ($MyInvocation.ExpectingInput) {
    $PipeInput = $input | Out-String
}

# ── 读取文件 ──────────────────────────────────────────────────
$FileContent = ""
if ($File -and (Test-Path $File)) {
    $FileContent = Get-Content $File -Raw -Encoding UTF8
    Write-Host "📄 读取文件: $File ($([math]::Round((Get-Item $File).Length/1KB,1)) KB)" -ForegroundColor DarkGray
}

# ── 组合消息 ──────────────────────────────────────────────────
$Message = ($Question -join " ").Trim()
if ($PipeInput.Trim()) {
    $Message += "`n`n以下是命令输出内容：`n``````json`n$($PipeInput.Trim())`n``````"
}
if ($FileContent) {
    $fname = Split-Path $File -Leaf
    $Message += "`n`n以下是文件 [$fname] 的内容：`n``````$n$FileContent`n``````"
}

if (-not $Message.Trim()) {
    Write-Host ""
    Write-Host "Simon's AI Assistant (Claude Sonnet 5.5)" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "用法：" -ForegroundColor Yellow
    Write-Host "  .\ai.ps1 `"帮我写 Terraform 部署 AKS`""
    Write-Host "  .\ai.ps1 -f error.log `"分析这个错误`""
    Write-Host "  aws ec2 describe-instances | .\ai.ps1 `"找出所有异常实例`""
    Write-Host "  az vm list | .\ai.ps1 `"列出所有 VM 和状态`""
    Write-Host ""
    exit 0
}

# ── 系统提示 ──────────────────────────────────────────────────
$SystemPrompt = @"
You are Simon's personal AI assistant and expert cloud architect specializing in AWS and Azure.

Your specialties:
- AWS: EC2, EKS, S3, RDS, Lambda, CloudFormation, Organizations (multi-account), Transit Gateway (cross-region), IAM, Cost Explorer, GuardDuty
- Azure: AKS, VM, Blob Storage, Azure AD, ARM/Bicep, multiple subscriptions, Policy, Monitor, Defender
- Terraform: AWS + Azure modules, state management, workspaces, remote backend
- Python: boto3, azure-sdk, pandas, automation scripts
- Troubleshooting: read CLI output/errors, explain root cause, provide exact working fix
- Architecture: ASCII/Mermaid diagrams, HA/DR design, cost optimization

Rules:
- Always explain root cause first, then give complete working fix
- Provide complete code with comments, never truncate
- Reply in the same language the user writes in (Chinese or English)
"@

# ── 调用 Claude API ───────────────────────────────────────────
Write-Host ""
Write-Host "🤖 Claude 思考中..." -ForegroundColor Blue

$Body = @{
    model      = $MODEL
    max_tokens = 8000
    system     = $SystemPrompt
    messages   = @(
        @{ role = "user"; content = $Message }
    )
} | ConvertTo-Json -Depth 10

try {
    $Response = Invoke-RestMethod `
        -Uri $API_URL `
        -Method Post `
        -Headers @{
            "x-api-key"         = $API_KEY
            "anthropic-version" = "2023-06-01"
            "content-type"      = "application/json"
        } `
        -Body ([System.Text.Encoding]::UTF8.GetBytes($Body)) `
        -TimeoutSec 120

    $Reply = ($Response.content | Where-Object { $_.type -eq "text" } | ForEach-Object { $_.text }) -join "`n"

    Write-Host ""
    Write-Host "─────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host $Reply
    Write-Host "─────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host ""

    if ($Response.usage) {
        Write-Host "📊 Tokens: 输入 $($Response.usage.input_tokens) / 输出 $($Response.usage.output_tokens)" -ForegroundColor DarkGray
    }
}
catch {
    $errMsg = $_.Exception.Message
    $body   = $_.ErrorDetails.Message
    Write-Host ""
    Write-Host "❌ 请求失败: $errMsg" -ForegroundColor Red
    if ($body) { Write-Host $body -ForegroundColor DarkGray }
    if ($errMsg -match "401") { Write-Host "→ API Key 无效，请检查: https://console.anthropic.com/settings/keys" -ForegroundColor Yellow }
    if ($errMsg -match "429") { Write-Host "→ 请求太频繁，等 1 分钟再试" -ForegroundColor Yellow }
    if ($errMsg -match "529") { Write-Host "→ Claude 目前繁忙，请稍后再试" -ForegroundColor Yellow }
}
