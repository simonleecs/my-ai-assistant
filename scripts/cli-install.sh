#!/bin/bash
# ============================================================
# Simon's AI Assistant - CLI 安装脚本 (Claude Sonnet 5.5)
#
# 支持：AWS CloudShell、Azure Cloud Shell、任何 Linux/macOS 终端
#
# 一键安装：
#   curl -sL https://raw.githubusercontent.com/simonleecs/my-ai-assistant/main/scripts/cli-install.sh | bash
#
# 安装后设置 API Key（只需一次）：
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
# Simon's AI Assistant - ai 命令 (Claude Sonnet 5.5)
#
# 用法:
#   ai "帮我写 Terraform 部署 EKS"
#   ai -f error.log "分析这个错误"
#   aws ec2 describe-instances | ai "找出所有异常实例"
#   az vm list | ai "列出所有停止的 VM"
#   cat terraform.tf | ai "审查这个 Terraform 配置"
# ============================================================

API_URL="https://api.anthropic.com/v1/messages"
MODEL="claude-sonnet-5-5"
API_KEY="${CLAUDE_API_KEY:-}"

# 颜色
RED='\033[0;31m'; YELLOW='\033[1;33m'; GREEN='\033[0;32m'
BLUE='\033[0;34m'; GRAY='\033[0;37m'; NC='\033[0m'

# 检查 API Key
if [ -z "$API_KEY" ]; then
    echo ""
    echo -e "${RED}❌ 未设置 Claude API Key！${NC}"
    echo ""
    echo -e "${YELLOW}请运行（只需一次）：${NC}"
    echo '  export CLAUDE_API_KEY="sk-ant-你的key"'
    echo '  echo '"'"'export CLAUDE_API_KEY="sk-ant-你的key"'"'"' >> ~/.bashrc'
    echo ""
    echo -e "${GREEN}申请 API Key: https://console.anthropic.com/settings/keys${NC}"
    echo ""
    exit 1
fi

# 检查 curl
if ! command -v curl &>/dev/null; then
    echo -e "${RED}❌ 需要 curl，请先安装${NC}"
    exit 1
fi

# 读取管道输入
PIPE_INPUT=""
if [ ! -t 0 ]; then
    PIPE_INPUT=$(cat)
fi

# 读取文件 (-f flag)
FILE_CONTENT=""
FILE_NAME=""
if [ "$1" = "-f" ] && [ -n "$2" ] && [ -f "$2" ]; then
    FILE_NAME="$2"
    FILE_CONTENT=$(cat "$2")
    echo -e "${GRAY}📄 读取文件: $2${NC}"
    shift 2
fi

# 组合问题
MESSAGE="$*"

if [ -n "$PIPE_INPUT" ]; then
    MESSAGE="$MESSAGE

以下是命令输出内容：
\`\`\`
$PIPE_INPUT
\`\`\`"
fi

if [ -n "$FILE_CONTENT" ]; then
    MESSAGE="$MESSAGE

以下是文件 [$FILE_NAME] 的内容：
\`\`\`
$FILE_CONTENT
\`\`\`"
fi

if [ -z "$(echo "$MESSAGE" | tr -d '[:space:]')" ]; then
    echo ""
    echo -e "${BLUE}Simon's AI Assistant (Claude Sonnet 5.5)${NC}"
    echo ""
    echo "用法："
    echo '  ai "帮我写 Terraform 部署 EKS"'
    echo '  ai -f error.log "分析这个错误"'
    echo '  aws ec2 describe-instances | ai "找出异常实例"'
    echo '  az vm list | ai "列出所有停止的 VM"'
    echo '  cat terraform.tf | ai "审查这个配置"'
    echo ""
    exit 0
fi

SYSTEM_PROMPT="You are Simon's personal AI assistant and expert cloud architect specializing in AWS and Azure.

Your specialties:
- AWS: EC2, EKS, S3, RDS, Lambda, CloudFormation, Organizations (multi-account), Transit Gateway (cross-region), IAM, GuardDuty, Cost Explorer
- Azure: AKS, VM, Blob Storage, Azure AD, ARM/Bicep, multiple subscriptions, Policy, Monitor, Defender
- Terraform: AWS + Azure modules, state management, workspaces, remote backend
- Python: boto3, azure-sdk, pandas, automation scripts
- Troubleshooting: analyze CLI output and errors, explain root cause, provide exact working fix
- Architecture: ASCII/Mermaid diagrams, HA/DR design, cost optimization

Rules:
- Always explain root cause first, then give the complete working fix
- Provide complete code with comments, never truncate
- Reply in the same language the user writes in (Chinese or English)"

# 构建 JSON body
BODY=$(python3 -c "
import json, sys
msg = sys.stdin.read()
print(json.dumps({
    'model': '$MODEL',
    'max_tokens': 8000,
    'system': '''$SYSTEM_PROMPT''',
    'messages': [{'role': 'user', 'content': msg}]
}))
" <<< "$MESSAGE" 2>/dev/null) || \
BODY="{\"model\":\"$MODEL\",\"max_tokens\":8000,\"system\":\"You are an expert AWS and Azure cloud architect. Explain root cause first, give complete working fixes. Reply in user's language.\",\"messages\":[{\"role\":\"user\",\"content\":$(echo "$MESSAGE" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))' 2>/dev/null || echo '\"'"$MESSAGE"'\"')}]}"

echo ""
echo -e "${BLUE}🤖 Claude 思考中...${NC}"
echo ""

RESPONSE=$(curl -s -X POST "$API_URL" \
    -H "x-api-key: $API_KEY" \
    -H "anthropic-version: 2023-06-01" \
    -H "content-type: application/json" \
    --data-raw "$BODY" \
    --max-time 120)

# 解析响应
if command -v python3 &>/dev/null; then
    REPLY=$(python3 -c "
import json, sys
data = json.loads(sys.stdin.read())
if 'content' in data:
    texts = [b['text'] for b in data['content'] if b.get('type') == 'text']
    print('\n'.join(texts))
    if 'usage' in data:
        u = data['usage']
        print(f\"\n\033[0;37m📊 Tokens: 输入 {u.get('input_tokens',0)} / 输出 {u.get('output_tokens',0)}\033[0m\")
elif 'error' in data:
    print(f\"错误: {data['error'].get('message','未知错误')}\")
else:
    print(data)
" <<< "$RESPONSE")
else
    REPLY=$(echo "$RESPONSE" | grep -o '"text":"[^"]*"' | head -1 | sed 's/"text":"//;s/"$//')
fi

echo -e "${GRAY}─────────────────────────────────────────${NC}"
echo "$REPLY"
echo -e "${GRAY}─────────────────────────────────────────${NC}"
echo ""
SCRIPT

chmod +x "$INSTALL_DIR/ai"

# 添加到 PATH
SHELL_RC="$HOME/.bashrc"
[ -f "$HOME/.zshrc" ] && SHELL_RC="$HOME/.zshrc"

if [[ ":$PATH:" != *":$INSTALL_DIR:"* ]]; then
    echo "export PATH=\"$INSTALL_DIR:\$PATH\"" >> "$HOME/.bashrc"
    [ -f "$HOME/.zshrc" ] && echo "export PATH=\"$INSTALL_DIR:\$PATH\"" >> "$HOME/.zshrc"
    export PATH="$INSTALL_DIR:$PATH"
fi

echo ""
echo -e "\033[0;32m✅ 安装完成！\033[0m"
echo ""
echo "下一步 — 设置你的 Claude API Key（只需一次）："
echo ""
echo '  export CLAUDE_API_KEY="sk-ant-你的key"'
echo '  echo '"'"'export CLAUDE_API_KEY="sk-ant-你的key"'"'"' >> ~/.bashrc'
echo ""
echo "申请 API Key: https://console.anthropic.com/settings/keys"
echo ""
echo "使用方法："
echo '  ai "如何在 AWS 创建跨区域 VPC?"'
echo '  aws ec2 describe-instances | ai "找出所有停止的实例"'
echo '  az group list | ai "总结这些资源组"'
echo '  cat error.log | ai "分析这些错误"'
echo ""
