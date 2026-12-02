#!/bin/bash
# ============================================================
# ai-fix — Simon's AI Agent (Claude Sonnet 5.5)
# 真正进入客户的 AWS / Azure 环境里看问题、修问题。
#
# 安装后用法（在 AWS CloudShell / Azure Cloud Shell）:
#   ai-fix "audit 这个账号,找出闲置资源和浪费的钱"
#   ai-fix "检查安全组,列出开放 0.0.0.0/0 的入口"
#   ai-fix --yes "删除所有未关联的弹性 IP"     # --yes 跳过写操作确认(危险)
#
# 前提: export CLAUDE_API_KEY="sk-ant-..."
# ============================================================

if [ -z "$CLAUDE_API_KEY" ]; then
    echo "❌ 未设置 CLAUDE_API_KEY"
    echo "   export CLAUDE_API_KEY=\"sk-ant-你的key\""
    exit 1
fi
command -v python3 &>/dev/null || { echo "❌ 需要 python3 (CloudShell 自带)"; exit 1; }

exec python3 - "$@" << 'PYEOF'
import json, os, subprocess, sys, urllib.request

API_URL = os.environ.get("AI_API_URL", "https://api.anthropic.com/v1/messages")
API_KEY = os.environ["CLAUDE_API_KEY"]
MODEL = "claude-sonnet-5-5"
MAX_TURNS = 25
MAX_OUTPUT = 6000

args = sys.argv[1:]
ASSUME_YES = "--yes" in args
args = [a for a in args if a != "--yes"]
GOAL = " ".join(args).strip()
if not GOAL:
    print("用法: ai-fix [--yes] \"任务描述\"")
    print("  ai-fix \"audit 这个账号,找出闲置资源和浪费\"")
    print("  ai-fix --yes \"删除未关联的弹性 IP\"   (跳过写确认,危险)")
    sys.exit(0)

import datetime

SYSTEM = f"""You are Simon's AI agent, running inside the customer's AWS CloudShell or Azure Cloud Shell. You can actually inspect and change the customer's cloud environment through tools.

Today's UTC date: {datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d')} (write ISO timestamps literally, never use $() or shell substitution).

Workflow:
1. First run read-only commands (aws sts get-caller-identity / az account show) to identify the account, then explore resources relevant to the task.
2. Diagnose thoroughly before changing anything. Prefer commands with filters/pagination to keep output small.
3. For any state-changing command (create/delete/modify/stop/attach/authorize/update), first explain to the user what it does and why, then call the tool anyway — the runtime will ask the user for y/N confirmation before executing.
4. Commands are single CLI commands — no pipes, no ;, no $() — the runtime rejects them. Use --query/--output to shape output instead.
5. Finish with a clear summary: what you found, what you changed, and any recommendations.
Reply in the user's language (Chinese/English as they write)."""

TOOLS = [
    {
        "name": "run_aws",
        "description": "Run an AWS CLI command in the customer's CloudShell (their credentials, their account). Read-only commands run automatically; state-changing commands require user confirmation at runtime.",
        "input_schema": {
            "type": "object",
            "properties": {"command": {"type": "string", "description": "Full aws CLI command, e.g. aws ec2 describe-instances --region us-east-1 --query 'Reservations[].Instances[].InstanceId'"}},
            "required": ["command"],
        },
    },
    {
        "name": "run_az",
        "description": "Run an Azure CLI command in the customer's Cloud Shell. Read-only commands run automatically; state-changing commands require user confirmation at runtime.",
        "input_schema": {
            "type": "object",
            "properties": {"command": {"type": "string", "description": "Full az CLI command, e.g. az vm list --output table"}},
            "required": ["command"],
        },
    },
]

def is_readonly(cmd):
    t = cmd.split()
    if not t:
        return False
    c = t[0]
    if c == "aws":
        op = t[2] if len(t) > 2 else ""
        return op.startswith(("describe", "list", "get")) or op in ("ls", "help")
    if c == "az":
        op = t[2] if len(t) > 2 else (t[1] if len(t) > 1 else "")
        return op in ("list", "show", "version", "--version", "account") or t[1:2] == ["account"] or op.startswith("list-")
    return False

def run_tool(name, args):
    cmd = args.get("command", "")
    if name == "run_aws" and not cmd.startswith("aws "):
        cmd = "aws " + cmd
    if name == "run_az" and not cmd.startswith(("az ", "azure ")):
        cmd = "az " + cmd
    t = cmd.split()
    if t[0] not in ("aws", "az"):
        return "ERROR: only aws / az CLI commands are allowed."
    # block dangerous pipes/redirects to keep it CLI-only
    if any(ch in cmd for ch in (";", "|", "&&", ">", "<", "`", "$(")):
        return "ERROR: no shell operators allowed, single CLI command only."
    readonly = is_readonly(cmd)
    if readonly:
        print(f"\033[0;36m  ▶ [只读] {cmd}\033[0m")
    else:
        print(f"\033[1;33m  ⚠ [写操作] {cmd}\033[0m")
        if not ASSUME_YES:
            try:
                ans = input("    执行这条命令吗? [y/N]: ").strip().lower()
            except EOFError:
                ans = "n"
            if ans not in ("y", "yes"):
                return "SKIPPED by user (not executed)."
        else:
            print("    (--yes 已跳过确认)")
    try:
        r = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=180)
        out = (r.stdout or "") + (("\nSTDERR: " + r.stderr) if r.stderr.strip() else "")
        out = out.strip()[:MAX_OUTPUT]
        return f"(exit {r.returncode})\n{out}" if out else f"(exit {r.returncode}, no output)"
    except subprocess.TimeoutExpired:
        return "ERROR: command timed out (180s)."

def call_claude(messages):
    body = json.dumps({
        "model": MODEL,
        "max_tokens": 4096,
        "system": SYSTEM,
        "tools": TOOLS,
        "messages": messages,
    }).encode()
    req = urllib.request.Request(API_URL, data=body, headers={
        "x-api-key": API_KEY,
        "anthropic-version": "2023-06-01",
        "content-type": "application/json",
    })
    with urllib.request.urlopen(req, timeout=300) as resp:
        return json.loads(resp.read())

print(f"\033[1;34m🤖 ai-fix 启动 — 目标: {GOAL}\033[0m")
if ASSUME_YES:
    print("\033[0;31m⚠ --yes 模式:写操作不再询问,自担风险\033[0m")
print("\033[0;37m" + "─" * 50 + "\033[0m")

messages = [{"role": "user", "content": GOAL}]
try:
    for turn in range(MAX_TURNS):
        data = call_claude(messages)
        if "error" in data:
            print(f"\033[0;31m❌ API 错误: {data['error'].get('message')}\033[0m")
            sys.exit(1)
        tool_uses = [b for b in data.get("content", []) if b.get("type") == "tool_use"]
        for b in data.get("content", []):
            if b.get("type") == "text" and b.get("text", "").strip():
                print(b["text"])
        messages.append({"role": "assistant", "content": data["content"]})
        if not tool_uses:
            break
        results = []
        for tu in tool_uses:
            out = run_tool(tu["name"], tu.get("input", {}))
            results.append({
                "type": "tool_result",
                "tool_use_id": tu["id"],
                "content": out,
            })
        messages.append({"role": "user", "content": results})
    else:
        print(f"\033[0;33m⚠ 达到最大轮数 ({MAX_TURNS}),到此为止\033[0m")
except KeyboardInterrupt:
    print("\n\033[0;33m已中断\033[0m")
except Exception as e:
    print(f"\033[0;31m❌ {e}\033[0m")
    sys.exit(1)
print("\033[0;37m" + "─" * 50 + "\033[0m")
print("\033[0;32m✅ 完成\033[0m")
PYEOF
