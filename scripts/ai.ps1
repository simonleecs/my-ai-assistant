# ============================================================
# Simon's AI Agent - PowerShell 本机版 (Claude Sonnet 5.5)
#
# 本机 Agent(能看和修这台电脑,像 Kiro 那样):
#   .\ai.ps1 "why my laptop slow, help me fix"
#   .\ai.ps1 "清理 C 盘垃圾文件,先给我看要删什么"
#   .\ai.ps1 -yes "关闭无用的自启程序"        # -yes 跳过写确认(危险)
#
# 普通问答 / 文件分析:
#   .\ai.ps1 -f error.log "分析这个错误"
#
# 双重审查:   .\ai.ps1 -review "审查这段代码:[代码]"
# 上下文快照: .\ai.ps1 -backup snap.txt "当前进度" / -resume snap.txt "继续"
#
# API Key(只需一次):
#   [Environment]::SetEnvironmentVariable("CLAUDE_API_KEY","sk-ant-你的key","User")
# ============================================================

# ── 参数解析 ──────────────────────────────────────────────────
$File = ""; $Review = $false; $Backup = ""; $Resume = ""; $Yes = $false
$QuestionParts = @(); $i = 0
while ($i -lt $args.Count) {
    switch ($args[$i]) {
        "-f"      { $i++; $File = $args[$i] }
        "-File"   { $i++; $File = $args[$i] }
        "-review" { $Review = $true }
        "-backup" { $i++; $Backup = $args[$i] }
        "-resume" { $i++; $Resume = $args[$i] }
        "-yes"    { $Yes = $true }
        default   { $QuestionParts += $args[$i] }
    }
    $i++
}

# ── API 设置 ──────────────────────────────────────────────────
$API_KEY = if ($env:CLAUDE_API_KEY) { $env:CLAUDE_API_KEY } else { "" }
$API_URL = "https://api.anthropic.com/v1/messages"
$MODEL   = "claude-sonnet-5-5"
$MAX_TURNS = 20
$MAX_OUTPUT = 6000

if (-not $API_KEY) {
    Write-Host "`n❌ 未设置 Claude API Key！" -ForegroundColor Red
    Write-Host "请运行（只需一次）：" -ForegroundColor Yellow
    Write-Host '  [Environment]::SetEnvironmentVariable("CLAUDE_API_KEY","sk-ant-你的key","User")' -ForegroundColor Cyan
    exit 1
}

$Today = (Get-Date).ToUniversalTime().ToString("yyyy-MM-dd")
$AgentSystem = @"
You are Simon's AI agent running directly on his Windows laptop (PowerShell 5.1). You can actually inspect and fix this machine through the run_ps tool.

Today: $Today (UTC). OS: Windows 10/11, low-spec hardware (i3, 4GB RAM).

Workflow:
1. Investigate first with read-only commands (Get-Process, Get-CimInstance, Get-PSDrive, Get-Service, etc.).
2. Diagnose the root cause before changing anything. Keep commands quick (avoid long Get-Counter sampling).
3. For any state-changing command (Remove/Set/Stop/Restart/Clear/Start-Process/registry edits/service changes), first explain to the user what it does and why, then call the tool anyway - the runtime asks the user y/N before executing.
4. Never touch files under user profile credentials, browser profiles, or anything marked secret.
5. Finish with: root cause, what you changed, what to monitor next.
Reply in the user's language (Chinese/English as they write).
"@

$Tools = @(
    @{
        name = "run_ps"
        description = "Run a PowerShell command on this Windows laptop. Read-only commands run automatically; state-changing ones require user confirmation at runtime."
        input_schema = @{
            type = "object"
            properties = @{ command = @{ type = "string"; description = "PowerShell command, e.g. Get-Process | Sort-Object WorkingSet -Descending | Select-Object -First 10 Name,WS" } }
            required = @("command")
        }
    }
)

# ── 只读判断:cmdlet 前缀白名单 ───────────────────────────────
# ── 只读判断:黑名单危险写操作，其余全放行 ──────────────────
$WriteVerbs = @(
    'remove','delete','stop','restart','start','set','new','add','clear',
    'invoke-expression','iex','invoke-command','icm',
    'rename','move','copy','export','import','out-file','tee-object',
    'enable','disable','unregister','register','update','install','uninstall',
    'reset','repair','restore','protect','grant','revoke','format-volume',
    'send','write-eventlog','compress','expand'
)

function Test-ReadOnlyCmd([string]$cmd) {
    # 分段:按管道 | 和分号 ;
    $segments = $cmd -split '[|;]'
    foreach ($seg in $segments) {
        $s = $seg.Trim()
        if (-not $s) { continue }
        # 剥掉变量赋值: $var = ...
        $s = $s -replace '^\$[A-Za-z_][A-Za-z0-9_]*\s*=\s*',''
        # 剥掉括号开头的 (...)
        $s = $s.TrimStart('(','[')
        # 取第一个词
        $t = ($s.Trim() -split '\s+')[0]
        if (-not $t) { continue }
        $tl = $t.ToLower().TrimEnd(';').TrimStart('@','$','(','[')
        # 检查是否是危险写 verb
        $verb = ($tl -split '-')[0]
        if ($verb -in $WriteVerbs) { return $false }
        # iex / rm / del 单独拦
        if ($tl -in @('iex','rm','del','rd','md','mkdir','rmdir','cp','mv')) { return $false }
    }
    return $true
}

# ── 执行工具(带确认闸门)─────────────────────────────────────
function Invoke-LocalCommand([string]$cmd) {
    if ([string]::IsNullOrWhiteSpace($cmd)) { return "ERROR: empty command" }
    $readonly = Test-ReadOnlyCmd $cmd
    if ($readonly) {
        Write-Host "  ▶ [只读] $cmd" -ForegroundColor Cyan
    } else {
        Write-Host "  ⚠ [写操作] $cmd" -ForegroundColor Yellow
        if (-not $Yes) {
            $ans = Read-Host "    执行这条命令吗? [y/N]"
            if ($ans -notin @('y','Y','yes')) { return "SKIPPED by user (not executed)." }
        } else { Write-Host "    (-yes 已跳过确认)" -ForegroundColor DarkYellow }
    }
    try {
        $out = Invoke-Expression $cmd 2>&1 | Out-String
        $out = $out.Trim()
        if ($out.Length -gt $MAX_OUTPUT) { $out = $out.Substring(0, $MAX_OUTPUT) + "`n...(truncated)" }
        if ($out) { return $out } else { return "(no output)" }
    } catch { return "ERROR: $($_.Exception.Message)" }
}

# ── 调用 Claude(带对话历史)─────────────────────────────────
function Invoke-ClaudeAgent($Messages) {
    $body = @{
        model      = $MODEL
        max_tokens = 4096
        system     = $AgentSystem
        tools      = $Tools
        messages   = $Messages
    } | ConvertTo-Json -Depth 20
    $r = Invoke-RestMethod -Uri $API_URL -Method Post -TimeoutSec 300 `
        -Headers @{ "x-api-key" = $API_KEY; "anthropic-version" = "2023-06-01"; "content-type" = "application/json" } `
        -Body ([System.Text.Encoding]::UTF8.GetBytes($body))
    return $r
}

function Invoke-ClaudePlain([string]$Message, [string]$SystemOverride = "") {
    $sys = if ($SystemOverride) { $SystemOverride } else { "You are Simon's personal AI assistant and expert cloud architect (AWS/Azure). Reply in user's language, be concise." }
    $body = @{ model = $MODEL; max_tokens = 4096; system = $sys; messages = @(@{ role = "user"; content = $Message }) } | ConvertTo-Json -Depth 10
    $r = Invoke-RestMethod -Uri $API_URL -Method Post -TimeoutSec 120 `
        -Headers @{ "x-api-key" = $API_KEY; "anthropic-version" = "2023-06-01"; "content-type" = "application/json" } `
        -Body ([System.Text.Encoding]::UTF8.GetBytes($body))
    return ($r.content | Where-Object { $_.type -eq "text" } | ForEach-Object { $_.text }) -join "`n"
}

# ── 读取管道 / 文件 ───────────────────────────────────────────
$PipeInput = ""
if ($MyInvocation.ExpectingInput) { $PipeInput = $input | Out-String }
$FileContent = ""
if ($File -and (Test-Path $File)) {
    $FileContent = Get-Content $File -Raw -Encoding UTF8
    Write-Host "📄 读取文件: $File ($([math]::Round((Get-Item $File).Length/1KB,1)) KB)" -ForegroundColor DarkGray
}

$Message = ($QuestionParts -join " ").Trim()
if ($PipeInput.Trim()) { $Message += "`n`n命令输出：`n``````$($PipeInput.Trim())``````" }
if ($FileContent)      { $Message += "`n`n文件 [$(Split-Path $File -Leaf)]：`n``````$FileContent``````" }

# ── 无输入:交互模式 ──────────────────────────────────────────
if (-not $Message.Trim() -and -not $Review -and -not $Backup -and -not $Resume) {
    Write-Host ""
    Write-Host "Simon's AI Agent (Claude Sonnet 5.5)" -ForegroundColor Cyan
    Write-Host ""
    $Message = Read-Host "你的问题 / 任务"
    if (-not $Message.Trim()) {
        Write-Host ""
        Write-Host "用法示例：" -ForegroundColor Yellow
        Write-Host '  .\ai.ps1 "why my laptop slow, help me fix"'
        Write-Host '  .\ai.ps1 -f error.log "分析这个错误"'
        Write-Host '  .\ai.ps1 -review "审查代码" / -backup snap.txt / -resume snap.txt'
        exit 0
    }
}

# ════════════════════════════════════════════════════════════
# -backup / -resume / -review(与之前相同)
# ════════════════════════════════════════════════════════════
if ($Backup) {
    if (-not $Message.Trim()) { Write-Host "❌ 请同时提供内容: .\ai.ps1 -backup snapshot.txt `"上下文`"" -ForegroundColor Red; exit 1 }
    Write-Host "`n🤖 正在生成上下文摘要..." -ForegroundColor Blue
    $text = Invoke-ClaudePlain $Message "Summarize into a compact handover document: 1.GOAL 2.PROGRESS 3.CURRENT STATE 4.NEXT STEPS 5.KEY CONTEXT. Reply in input language."
    $snapshot = "# AI 上下文快照 — $(Get-Date -Format 'yyyy-MM-dd HH:mm')`n# 用法: .\ai.ps1 -resume `"$Backup`" `"继续做剩下的任务`"`n$($text)`n# 原始内容:`n$Message"
    [System.IO.File]::WriteAllText($Backup, $snapshot, [System.Text.Encoding]::UTF8)
    Write-Host "✅ 已保存: $Backup" -ForegroundColor Green
    exit 0
}
if ($Resume) {
    if (-not (Test-Path $Resume)) { Write-Host "❌ 找不到: $Resume" -ForegroundColor Red; exit 1 }
    $snapshot = Get-Content $Resume -Raw -Encoding UTF8
    $msg = "# CONTEXT HANDOVER`n$snapshot`n`n# CONTINUE REQUEST`n$Message"
    $text = Invoke-ClaudePlain $msg
    Write-Host $text
    exit 0
}
if ($Review) {
    Write-Host "`n🔍 双重审查模式`n" -ForegroundColor Cyan
    $r1 = Invoke-ClaudePlain $Message
    Write-Host "══════════ 第一轮结果 ══════════" -ForegroundColor Cyan
    Write-Host $r1
    Write-Host "════════════════════════════════" -ForegroundColor Cyan
    $confirm = Read-Host "继续第二轮审查? (y/n)"
    if ($confirm -in @('y','Y')) {
        $r2 = Invoke-ClaudePlain "Previous AI answer to review critically - find what it missed (security, edge cases, bugs):`n`nREQUEST: $Message`n`nANSWER: $r1" "You are a strict independent auditor. Find gaps and risks. Be direct."
        Write-Host "══════════ 第二轮审查 ══════════" -ForegroundColor Magenta
        Write-Host $r2
        Write-Host "════════════════════════════════" -ForegroundColor Magenta
    }
    exit 0
}

# ════════════════════════════════════════════════════════════
# Agent 模式:循环 = Claude → run_ps → 回传 → 直到完成
# ════════════════════════════════════════════════════════════
Write-Host "`n🤖 Agent 启动 — 目标: $Message" -ForegroundColor Blue
if ($Yes) { Write-Host "⚠ -yes 模式:写操作不再询问" -ForegroundColor Red }
Write-Host ("─" * 50) -ForegroundColor DarkGray

$Messages = [System.Collections.ArrayList]::new()
[void]$Messages.Add(@{ role = "user"; content = $Message })

for ($turn = 1; $turn -le $MAX_TURNS; $turn++) {
    try { $r = Invoke-ClaudeAgent $Messages } catch {
        $err = $_.ErrorDetails.Message
        Write-Host "❌ API 错误: $($_.Exception.Message) $err" -ForegroundColor Red; exit 1
    }
    $content = @($r.content)
    foreach ($b in $content) {
        if ($b.type -eq 'text' -and $b.text -and $b.text.Trim()) { Write-Host $b.text }
    }
    [void]$Messages.Add(@{ role = 'assistant'; content = $content })

    $toolUses = @($content | Where-Object { $_.type -eq 'tool_use' })
    if (-not $toolUses -or $toolUses.Count -eq 0) { break }

    $results = [System.Collections.ArrayList]::new()
    foreach ($tu in $toolUses) {
        $out = Invoke-LocalCommand $tu.input.command
        [void]$results.Add(@{ type = 'tool_result'; tool_use_id = $tu.id; content = $out })
    }
    [void]$Messages.Add(@{ role = 'user'; content = $results })
    if ($turn -eq $MAX_TURNS) { Write-Host "⚠ 达到最大轮数" -ForegroundColor Yellow }
}
Write-Host ("─" * 50) -ForegroundColor DarkGray
Write-Host "✅ 完成`n" -ForegroundColor Green
