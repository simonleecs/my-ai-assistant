#!/bin/bash
# ============================================================
# Simon's AI Assistant - CLI 安装脚本 (Claude Sonnet 5.5)
# 支持：AWS CloudShell、Azure Cloud Shell、任何 Linux/macOS 终端
#
# 一键安装：
#   curl -sL https://raw.githubusercontent.com/simonleecs/my-ai-assistant/main/scripts/cli-install.sh | bash
#
# 安装后设置 Key（只需一次）：
#   export CLAUDE_API_KEY="sk-ant-你的key"
#   echo 'export CLAUDE_API_KEY="sk-ant-你的key"' >> ~/.bashrc
# ============================================================

set -e
INSTALL_DIR="$HOME/.local/bin"
mkdir -p "$INSTALL_DIR"
echo "📦 安装 Simon's AI Assistant CLI..."

cat > "$INSTALL_DIR/ai" << 'SCRIPT'
#!/bin/bash
# ============================================================
# Simon's AI Assistant (Claude Sonnet 5.5)
#
# 普通用法:
#   ai "帮我写 Terraform 部署 EKS"
#   ai -f error.log "分析这个错误"
#   aws ec2 describe-instances | ai "找出异常实例"
#   az vm list | ai "列出停止的 VM"
#
# 双重审查:
#   ai -review "审查这段代码：[贴代码]"
#   cat main.tf | ai -review "找安全漏洞"
#
# Token 备用（打包/恢复上下文）:
#   ai -backup snapshot.txt "当前进度和问题"
#   ai -resume snapshot.txt "继续做剩下的任务"
# ============================================================

API_URL="https://api.anthropic.com/v1/messages"
MODEL="claude-sonnet-5-5"
API_KEY="${CLAUDE_API_KEY:-}"

RED='\033[0;31m'; YELLOW='\033[1;33m'; GREEN='\033[0;32m'
BLUE='\033[0;34m'; CYAN='\033[0;36m'; MAGENTA='\033[0;35m'
GRAY='\033[0;37m'; BOLD='\033[1m'; NC='\033[0m'

# ── 检查 Key ─────────────────────────────────────────────────
if [ -z "$API_KEY" ]; then
    echo -e "\n${RED}❌ 未设置 Claude API Key！${NC}"
    echo -e "\n${YELLOW}请运行（只需一次）：${NC}"
    echo '  export CLAUDE_API_KEY="sk-ant-你的key"'
    echo '  echo '"'"'export CLAUDE_API_KEY="sk-ant-你的key"'"'"' >> ~/.bashrc'
    echo -e "\n${GREEN}申请 Key: https://console.anthropic.com/settings/keys${NC}\n"
    exit 1
fi
command -v curl &>/dev/null || { echo -e "${RED}❌ 需要 curl${NC}"; exit 1; }

SYSTEM_PROMPT="You are Simon's personal AI assistant and expert cloud architect specializing in AWS and Azure. Specialties: EC2/EKS/S3/Lambda/CloudFormation, AKS/VM/Blob/ARM/Bicep, Terraform, Python (boto3/azure-sdk), multi-account cross-region, root cause analysis, architecture diagrams. Rules: explain root cause first, give complete working code with comments, never truncate. Reply in user's language."

# ── 调用 Claude 函数 ──────────────────────────────────────────
call_claude() {
    local MESSAGE="$1"
    local SYS="${2:-$SYSTEM_PROMPT}"

    local BODY
    if command -v python3 &>/dev/null; then
        BODY=$(python3 -c "
import json, sys
msg, sys_p = sys.argv[1], sys.argv[2]
print(json.dumps({'model':'$MODEL','max_tokens':8000,'system':sys_p,'messages':[{'role':'user','content':msg}]}))
" "$MESSAGE" "$SYS" 2>/dev/null)
    fi
    if [ -z "$BODY" ]; then
        BODY="{\"model\":\"$MODEL\",\"max_tokens\":8000,\"system\":\"$SYS\",\"messages\":[{\"role\":\"user\",\"content\":\"$(echo "$MESSAGE" | sed 's/"/\\"/g' | tr -d '\n')\"}]}"
    fi

    curl -s -X POST "$API_URL" \
        -H "x-api-key: $API_KEY" \
        -H "anthropic-version: 2023-06-01" \
        -H "content-type: application/json" \
        --data-raw "$BODY" \
        --max-time 120
}

parse_reply() {
    local RESPONSE="$1"
    if command -v python3 &>/dev/null; then
        python3 -c "
import json, sys
data = json.loads(sys.stdin.read())
if 'content' in data:
    texts = [b['text'] for b in data['content'] if b.get('type')=='text']
    print('\n'.join(texts))
    if 'usage' in data:
        u = data['usage']
        print(f\"\n\033[0;37m📊 Tokens: 输入 {u.get('input_tokens',0)} / 输出 {u.get('output_tokens',0)}\033[0m\")
elif 'error' in data:
    print(f\"错误: {data['error'].get('message','未知错误')}\", file=sys.stderr)
" <<< "$RESPONSE"
    else
        echo "$RESPONSE" | grep -o '"text":"[^"]*"' | head -1 | sed 's/"text":"//;s/"$//'
    fi
}

# ── 参数解析 ──────────────────────────────────────────────────
MODE="normal"
FILE=""
BACKUP_FILE=""
RESUME_FILE=""
ARGS=()

while [ $# -gt 0 ]; do
    case "$1" in
        -f|-File) FILE="$2"; shift 2 ;;
        -review)  MODE="review"; shift ;;
        -backup)  MODE="backup"; BACKUP_FILE="$2"; shift 2 ;;
        -resume)  MODE="resume"; RESUME_FILE="$2"; shift 2 ;;
        *) ARGS+=("$1"); shift ;;
    esac
done

# ── 读取管道 / 文件 ───────────────────────────────────────────
PIPE_INPUT=""
[ ! -t 0 ] && PIPE_INPUT=$(cat)

FILE_CONTENT=""
if [ -n "$FILE" ] && [ -f "$FILE" ]; then
    FILE_CONTENT=$(cat "$FILE")
    echo -e "${GRAY}📄 读取文件: $FILE${NC}"
fi

MESSAGE="${ARGS[*]}"
[ -n "$PIPE_INPUT" ] && MESSAGE="$MESSAGE

命令输出：
\`\`\`
$PIPE_INPUT
\`\`\`"
[ -n "$FILE_CONTENT" ] && MESSAGE="$MESSAGE

文件 [$FILE]：
\`\`\`
$FILE_CONTENT
\`\`\`"

# ── 显示用法 ──────────────────────────────────────────────────
if [ -z "$(echo "$MESSAGE" | tr -d '[:space:]')" ] && [ "$MODE" = "normal" ]; then
    echo -e "\n${CYAN}${BOLD}Simon's AI Assistant (Claude Sonnet 5.5)${NC}"
    echo -e "\n${YELLOW}普通用法：${NC}"
    echo '  ai "帮我写 Terraform 部署 EKS"'
    echo '  ai -f error.log "分析这个错误"'
    echo '  aws ec2 describe-instances | ai "找出异常实例"'
    echo -e "\n${YELLOW}双重审查：${NC}"
    echo '  ai -review "审查这段代码：[代码]"'
    echo '  cat main.tf | ai -review "找安全漏洞"'
    echo -e "\n${YELLOW}Token 备用：${NC}"
    echo '  ai -backup snapshot.txt "当前进度和问题"'
    echo '  ai -resume snapshot.txt "继续做剩下的任务"'
    echo ""
    exit 0
fi

# ════════════════════════════════════════════════════════════
# 功能 1：-backup  打包上下文
# ════════════════════════════════════════════════════════════
if [ "$MODE" = "backup" ]; then
    echo -e "\n${BLUE}🤖 生成上下文摘要...${NC}\n"
    BACKUP_SYS="Summarize the following conversation/task into a compact handover document so another AI can immediately continue. Include: 1.GOAL 2.PROGRESS (what done, key decisions, file paths) 3.CURRENT STATE (exact stop point) 4.NEXT STEPS (concrete tasks) 5.KEY CONTEXT (env details, constraints). Be concise but complete. Reply in input language."
    RESPONSE=$(call_claude "$MESSAGE" "$BACKUP_SYS")
    SUMMARY=$(parse_reply "$RESPONSE")
    SNAPSHOT="# AI 上下文快照 — $(date '+%Y-%m-%d %H:%M')
# 用法: ai -resume \"$BACKUP_FILE\" \"继续做剩下的任务\"
# ─────────────────────────────────────────────────────────

$SUMMARY

# ─────────────────────────────────────────────────────────
# 原始内容:
$MESSAGE"
    echo "$SNAPSHOT" > "$BACKUP_FILE"
    echo -e "\n${GREEN}✅ 上下文已保存到: $BACKUP_FILE${NC}"
    echo -e "${YELLOW}继续时运行：${NC}"
    echo "  ai -resume \"$BACKUP_FILE\" \"继续做剩下的任务\""
    echo ""
    exit 0
fi

# ════════════════════════════════════════════════════════════
# 功能 2：-resume  从快照恢复
# ════════════════════════════════════════════════════════════
if [ "$MODE" = "resume" ]; then
    [ ! -f "$RESUME_FILE" ] && echo -e "${RED}❌ 找不到快照文件: $RESUME_FILE${NC}" && exit 1
    SNAPSHOT=$(cat "$RESUME_FILE")
    CONTINUE_MSG="${MESSAGE:-Please continue from where the previous AI left off, following the next steps in the context.}"
    FULL_MSG="# CONTEXT HANDOVER
$SNAPSHOT

# CONTINUE REQUEST
$CONTINUE_MSG"
    echo -e "\n${CYAN}🔄 从快照恢复上下文，继续工作...${NC}"
    echo -e "${GRAY}─────────────────────────────────────────${NC}"
    RESPONSE=$(call_claude "$FULL_MSG")
    parse_reply "$RESPONSE"
    echo -e "${GRAY}─────────────────────────────────────────${NC}\n"
    exit 0
fi

# ════════════════════════════════════════════════════════════
# 功能 3：-review  双重审查
# ════════════════════════════════════════════════════════════
if [ "$MODE" = "review" ]; then
    echo -e "\n${CYAN}${BOLD}🔍 双重审查模式${NC}\n"

    # 第一轮
    echo -e "${BLUE}【第一轮】Claude 分析中...${NC}\n"
    R1=$(call_claude "$MESSAGE")
    REPLY1=$(parse_reply "$R1")
    echo -e "${CYAN}══════════ 第一轮结果 ══════════${NC}"
    echo "$REPLY1"
    echo -e "${CYAN}════════════════════════════════${NC}\n"

    # 询问第二轮
    echo -e "${YELLOW}要进行第二轮审查吗？Claude 会换角度再检查一次，找第一轮遗漏的问题。${NC}"
    printf "继续第二轮？(y/n): "
    read -r CONFIRM
    if [ "$CONFIRM" = "y" ] || [ "$CONFIRM" = "Y" ]; then
        echo -e "\n${BLUE}【第二轮】换角度再审查...${NC}\n"
        REVIEW_MSG="You are a strict security and reliability auditor. A previous AI already reviewed the following request. Find anything it missed: security risks, edge cases, improvements, bugs.

ORIGINAL REQUEST:
$MESSAGE

PREVIOUS AI ANSWER:
$REPLY1

Give your independent review: What did the first answer miss? What could go wrong? What would you improve?"
        REVIEW_SYS="You are a strict independent auditor reviewing another AI's work. Find gaps, security issues, edge cases, and improvements. Be direct and specific."
        R2=$(call_claude "$REVIEW_MSG" "$REVIEW_SYS")
        echo -e "${MAGENTA}══════════ 第二轮审查 ══════════${NC}"
        parse_reply "$R2"
        echo -e "${MAGENTA}════════════════════════════════${NC}"
        echo -e "\n${GREEN}✅ 双重审查完成。综合两轮结果再决定怎么做。${NC}\n"
    else
        echo -e "${GRAY}跳过第二轮。${NC}\n"
    fi
    exit 0
fi

# ════════════════════════════════════════════════════════════
# 普通模式
# ════════════════════════════════════════════════════════════
echo -e "\n${BLUE}🤖 Claude 思考中...${NC}\n"
echo -e "${GRAY}─────────────────────────────────────────${NC}"
RESPONSE=$(call_claude "$MESSAGE")
parse_reply "$RESPONSE"
echo -e "${GRAY}─────────────────────────────────────────${NC}\n"
SCRIPT

chmod +x "$INSTALL_DIR/ai"

# ── 安装 ai-fix(Agent 模式:进入客户 AWS/Azure 看和修)────────
echo "📦 安装 ai-fix (Agent 模式)..."
AGENT_URL="https://raw.githubusercontent.com/simonleecs/my-ai-assistant/main/scripts/ai-agent.sh"
curl -sL "$AGENT_URL" -o "$INSTALL_DIR/ai-fix" && chmod +x "$INSTALL_DIR/ai-fix" && [ -s "$INSTALL_DIR/ai-fix" ] \
    && echo "✅ ai-fix 已安装" \
    || { echo "⚠ ai-fix 下载失败(网络?)，可稍后手动: curl -sL $AGENT_URL -o ~/.local/bin/ai-fix && chmod +x ~/.local/bin/ai-fix"; rm -f "$INSTALL_DIR/ai-fix"; }

# 添加到 PATH
if [[ ":$PATH:" != *":$INSTALL_DIR:"* ]]; then
    echo "export PATH=\"$INSTALL_DIR:\$PATH\"" >> "$HOME/.bashrc"
    [ -f "$HOME/.zshrc" ] && echo "export PATH=\"$INSTALL_DIR:\$PATH\"" >> "$HOME/.zshrc"
    export PATH="$INSTALL_DIR:$PATH"
fi

echo ""
echo -e "\033[0;32m✅ 安装完成！\033[0m"
echo ""
echo "设置 Claude API Key（只需一次）："
echo '  export CLAUDE_API_KEY="sk-ant-你的key"'
echo '  echo '"'"'export CLAUDE_API_KEY="sk-ant-你的key"'"'"' >> ~/.bashrc'
echo ""
echo "功能："
echo '  ai "问题"                           普通问答'
echo '  cat file | ai -review "找漏洞"      双重审查'
echo '  ai -backup snap.txt "当前进度"      打包上下文'
echo '  ai -resume snap.txt "继续"          恢复上下文'
echo '  ai-fix "audit 找闲置资源"          Agent 进入账号看和修'
echo '  ai-fix --yes "删除未关联弹性IP"     跳过写确认(危险)'
echo ""
