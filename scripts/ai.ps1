# ============================================================
# Simon's AI Assistant - PowerShell CLI (Claude Sonnet 5.5)
#
# 普通用法:
#   .\ai.ps1 "帮我写 Terraform 部署 AKS"
#   .\ai.ps1 -f error.log "分析这个错误"
#   aws ec2 describe-instances | .\ai.ps1 "找出所有异常实例"
#
# 双重审查（Claude 做第二意见）:
#   .\ai.ps1 -review "帮我审查这个 Terraform"
#   cat main.tf | .\ai.ps1 -review "找安全漏洞"
#
# Token 备用（上下文打包发给 Claude 继续）:
#   .\ai.ps1 -backup "summary.txt"   # 把对话历史导出
#   .\ai.ps1 -resume "summary.txt" "继续帮我解决这个问题"
#
# 安装 API Key（只需一次）:
#   [Environment]::SetEnvironmentVariable("CLAUDE_API_KEY","sk-ant-你的key","User")
# ============================================================

# ── 参数解析 ──────────────────────────────────────────────────
$File     = ""
$Review   = $false
$Backup   = ""
$Resume   = ""
$QuestionParts = @()
$i = 0
while ($i -lt $args.Count) {
    switch ($args[$i]) {
        "-f"       { $i++; $File   = $args[$i] }
        "-File"    { $i++; $File   = $args[$i] }
        "-review"  { $Review = $true }
        "-backup"  { $i++; $Backup = $args[$i] }
        "-resume"  { $i++; $Resume = $args[$i] }
        default    { $QuestionParts += $args[$i] }
    }
    $i++
}

# ── API 设置 ──────────────────────────────────────────────────
$API_KEY  = if ($env:CLAUDE_API_KEY) { $env:CLAUDE_API_KEY } else { "" }
$API_URL  = "https://api.anthropic.com/v1/messages"
$MODEL    = "claude-sonnet-5-5"

$SystemPrompt = @"
You are Simon's personal AI assistant and expert cloud architect specializing in AWS and Azure.
Specialties: EC2/EKS/S3/Lambda/CloudFormation, AKS/VM/Blob/ARM/Bicep, Terraform, Python (boto3/azure-sdk), multi-account cross-region, root cause analysis, architecture diagrams.
Rules: explain root cause first, give complete working code with comments, never truncate. Reply in user's language (Chinese or English).
"@

# ── 检查 API Key ──────────────────────────────────────────────
if (-not $API_KEY) {
    Write-Host "`n❌ 未设置 Claude API Key！" -ForegroundColor Red
    Write-Host "`n请运行（只需一次）：" -ForegroundColor Yellow
    Write-Host '  [Environment]::SetEnvironmentVariable("CLAUDE_API_KEY","sk-ant-你的key","User")' -ForegroundColor Cyan
    Write-Host "`n申请 Key: https://console.anthropic.com/settings/keys`n" -ForegroundColor Green
    exit 1
}

# ── 调用 Claude API 函数 ──────────────────────────────────────
function Invoke-Claude {
    param([string]$Message, [string]$SystemOverride = "")
    $sys  = if ($SystemOverride) { $SystemOverride } else { $SystemPrompt }
    $body = @{
        model      = $MODEL
        max_tokens = 8000
        system     = $sys
        messages   = @(@{ role = "user"; content = $Message })
    } | ConvertTo-Json -Depth 10

    try {
        $r = Invoke-RestMethod -Uri $API_URL -Method Post -TimeoutSec 120 `
            -Headers @{ "x-api-key" = $API_KEY; "anthropic-version" = "2023-06-01"; "content-type" = "application/json" } `
            -Body ([System.Text.Encoding]::UTF8.GetBytes($body))
        return @{
            text   = ($r.content | Where-Object { $_.type -eq "text" } | ForEach-Object { $_.text }) -join "`n"
            input  = $r.usage.input_tokens
            output = $r.usage.output_tokens
        }
    } catch {
        $err = $_.ErrorDetails.Message
        throw "API 错误: $($_.Exception.Message) $err"
    }
}

# ── 读取管道 / 文件 ───────────────────────────────────────────
$PipeInput = ""
if ($MyInvocation.ExpectingInput) { $PipeInput = $input | Out-String }

$FileContent = ""
if ($File -and (Test-Path $File)) {
    $FileContent = Get-Content $File -Raw -Encoding UTF8
    Write-Host "📄 读取文件: $File ($([math]::Round((Get-Item $File).Length/1KB,1)) KB)" -ForegroundColor DarkGray
}

# ── 组合主消息 ────────────────────────────────────────────────
$Message = ($QuestionParts -join " ").Trim()
if ($PipeInput.Trim()) { $Message += "`n`n命令输出：`n``````$($PipeInput.Trim())``````" }
if ($FileContent)      { $Message += "`n`n文件 [$(Split-Path $File -Leaf)]：`n``````$FileContent``````" }

# ════════════════════════════════════════════════════════════
# 功能 1：-backup  把当前问题打包成上下文快照文件
# ════════════════════════════════════════════════════════════
if ($Backup) {
    if (-not $Message.Trim()) {
        Write-Host "`n❌ 请同时提供要备份的内容，例如：" -ForegroundColor Red
        Write-Host "  .\ai.ps1 -backup snapshot.txt `"这里贴上你目前的问题和上下文`"`n" -ForegroundColor Yellow
        exit 1
    }
    Write-Host "`n🤖 正在生成上下文摘要..." -ForegroundColor Blue
    try {
        $r = Invoke-Claude -Message $Message -SystemOverride @"
Summarize the following conversation/task into a compact handover document so another AI can immediately continue the work. Include:
1. GOAL: What is being built/solved
2. PROGRESS: What has been done, key decisions made, file paths involved
3. CURRENT STATE: Exact point where work stopped
4. NEXT STEPS: Concrete remaining tasks
5. KEY CONTEXT: Any credentials format, environment details, constraints
Be concise but complete. Reply in the same language as the input.
"@
        $snapshot = @"
# AI 上下文快照 — $(Get-Date -Format 'yyyy-MM-dd HH:mm')
# 用法: .\ai.ps1 -resume "$Backup" "继续做剩下的任务"
# ─────────────────────────────────────────────────────────

$($r.text)

# ─────────────────────────────────────────────────────────
# 原始内容:
$Message
"@
        [System.IO.File]::WriteAllText($Backup, $snapshot, [System.Text.Encoding]::UTF8)
        Write-Host ""
        Write-Host "✅ 上下文已保存到: $Backup" -ForegroundColor Green
        Write-Host "   Tokens 使用: 输入 $($r.input) / 输出 $($r.output)" -ForegroundColor DarkGray
        Write-Host ""
        Write-Host "继续工作时运行：" -ForegroundColor Yellow
        Write-Host "  .\ai.ps1 -resume `"$Backup`" `"继续做剩下的任务`"`n" -ForegroundColor Cyan
    } catch { Write-Host "`n❌ $($_.Exception.Message)`n" -ForegroundColor Red }
    exit 0
}

# ════════════════════════════════════════════════════════════
# 功能 2：-resume  从快照文件恢复上下文继续工作
# ════════════════════════════════════════════════════════════
if ($Resume) {
    if (-not (Test-Path $Resume)) {
        Write-Host "`n❌ 找不到快照文件: $Resume`n" -ForegroundColor Red; exit 1
    }
    $snapshot = Get-Content $Resume -Raw -Encoding UTF8
    $continueMsg = if ($Message.Trim()) { $Message } else { "Please continue from where the previous AI left off, following the next steps in the context." }
    $fullMsg = "# CONTEXT HANDOVER`n$snapshot`n`n# CONTINUE REQUEST`n$continueMsg"

    Write-Host "`n🔄 从快照恢复上下文，继续工作..." -ForegroundColor Cyan
    Write-Host "─────────────────────────────────────────" -ForegroundColor DarkGray
    try {
        $r = Invoke-Claude -Message $fullMsg
        Write-Host $r.text
        Write-Host "─────────────────────────────────────────" -ForegroundColor DarkGray
        Write-Host "📊 Tokens: 输入 $($r.input) / 输出 $($r.output)`n" -ForegroundColor DarkGray
    } catch { Write-Host "`n❌ $($_.Exception.Message)`n" -ForegroundColor Red }
    exit 0
}

# ── 显示用法（无输入时） ──────────────────────────────────────
if (-not $Message.Trim()) {
    Write-Host ""
    Write-Host "Simon's AI Assistant (Claude Sonnet 5.5)" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "普通用法：" -ForegroundColor Yellow
    Write-Host "  .\ai.ps1 `"帮我写 Terraform 部署 AKS`""
    Write-Host "  .\ai.ps1 -f error.log `"分析这个错误`""
    Write-Host "  aws ec2 describe-instances | .\ai.ps1 `"找出所有异常实例`""
    Write-Host ""
    Write-Host "双重审查（Claude 做第二意见）：" -ForegroundColor Yellow
    Write-Host "  .\ai.ps1 -review `"帮我审查这段代码：[贴代码]`""
    Write-Host "  cat main.tf | .\ai.ps1 -review `"找安全漏洞`""
    Write-Host ""
    Write-Host "Token 备用（上下文打包 / 恢复）：" -ForegroundColor Yellow
    Write-Host "  .\ai.ps1 -backup snapshot.txt `"[贴上当前进度和问题]`""
    Write-Host "  .\ai.ps1 -resume snapshot.txt `"继续做剩下的任务`""
    Write-Host ""
    exit 0
}

# ════════════════════════════════════════════════════════════
# 功能 3：-review  双重审查（同一问题问两次，给你看两份结果）
# ════════════════════════════════════════════════════════════
if ($Review) {
    Write-Host ""
    Write-Host "🔍 双重审查模式 — 用两次独立调用交叉检查" -ForegroundColor Cyan
    Write-Host ""

    # 第一轮
    Write-Host "【第一轮】Claude 分析中..." -ForegroundColor Blue
    try {
        $r1 = Invoke-Claude -Message $Message
        Write-Host ""
        Write-Host "══════════ 第一轮结果 ══════════" -ForegroundColor Cyan
        Write-Host $r1.text
        Write-Host "════════════════════════════════" -ForegroundColor Cyan
        Write-Host "📊 Tokens: 输入 $($r1.input) / 输出 $($r1.output)" -ForegroundColor DarkGray
    } catch {
        Write-Host "❌ 第一轮失败: $($_.Exception.Message)" -ForegroundColor Red; exit 1
    }

    # 询问是否继续第二轮
    Write-Host ""
    Write-Host "要进行第二轮审查吗？Claude 会用不同角度再检查一次。" -ForegroundColor Yellow
    Write-Host "（找出第一轮可能遗漏的问题）" -ForegroundColor DarkGray
    $confirm = Read-Host "继续第二轮？(y/n)"

    if ($confirm -eq "y" -or $confirm -eq "Y" -or $confirm -eq "yes") {
        Write-Host ""
        Write-Host "【第二轮】换角度再审查..." -ForegroundColor Blue
        $reviewMsg = @"
You are a strict security and reliability auditor. A previous AI already reviewed the following request and gave an answer. Your job is to find anything it missed, any security risks, edge cases, or improvements. Be critical and thorough.

ORIGINAL REQUEST:
$Message

PREVIOUS AI ANSWER:
$($r1.text)

Now give your independent review: What did the first answer miss? What could go wrong? What would you do differently?
"@
        try {
            $r2 = Invoke-Claude -Message $reviewMsg -SystemOverride "You are a strict independent auditor reviewing another AI's work. Find gaps, security issues, edge cases, and improvements. Be direct and specific."
            Write-Host ""
            Write-Host "══════════ 第二轮审查 ══════════" -ForegroundColor Magenta
            Write-Host $r2.text
            Write-Host "════════════════════════════════" -ForegroundColor Magenta
            Write-Host "📊 Tokens: 输入 $($r2.input) / 输出 $($r2.output)" -ForegroundColor DarkGray
            Write-Host ""
            Write-Host "✅ 双重审查完成。综合两轮结果再决定怎么做。" -ForegroundColor Green
        } catch {
            Write-Host "❌ 第二轮失败: $($_.Exception.Message)" -ForegroundColor Red
        }
    } else {
        Write-Host "跳过第二轮。`n" -ForegroundColor DarkGray
    }
    exit 0
}

# ════════════════════════════════════════════════════════════
# 普通模式：单次问答
# ════════════════════════════════════════════════════════════
Write-Host "`n🤖 Claude 思考中..." -ForegroundColor Blue
try {
    $r = Invoke-Claude -Message $Message
    Write-Host ""
    Write-Host "─────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host $r.text
    Write-Host "─────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host "📊 Tokens: 输入 $($r.input) / 输出 $($r.output)`n" -ForegroundColor DarkGray
} catch {
    Write-Host "`n❌ $($_.Exception.Message)`n" -ForegroundColor Red
}
