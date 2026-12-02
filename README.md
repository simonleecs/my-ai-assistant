# 🤖 Simon's AI Assistant (Claude Sonnet 5.5)

强大的个人 AI 助手，支持网页、Windows PowerShell、AWS CloudShell、Azure Cloud Shell。

---

## 🌐 网页版（任何浏览器都能用）

打开：**https://simonleecs.github.io/my-ai-assistant**

1. 输入你的 Claude API Key（格式：`sk-ant-...`）
2. Key 只储存在你的浏览器，不会发到其他地方
3. 支持上传 CSV、Excel、TXT、log、Terraform、Python 等文件

> 申请 API Key：https://console.anthropic.com/settings/keys

---

## ☁️ AWS CloudShell 安装

在 AWS CloudShell 里运行（一次性安装）：

```bash
curl -sL https://raw.githubusercontent.com/simonleecs/my-ai-assistant/main/scripts/cli-install.sh | bash
```

设置 API Key（只需一次）：
```bash
export CLAUDE_API_KEY="sk-ant-你的key"
echo 'export CLAUDE_API_KEY="sk-ant-你的key"' >> ~/.bashrc
```

使用：
```bash
ai "帮我找出这个账号里所有公开的 S3 bucket"
aws ec2 describe-instances --region us-east-1 | ai "找出所有停止超过 7 天的实例"
aws cloudtrail lookup-events | ai "有没有可疑的 IAM 活动"
cat terraform.tf | ai "审查这个配置有没有安全问题"
```

---

## ☁️ Azure Cloud Shell 安装

在 Azure Cloud Shell（Bash 模式）里运行（一次性安装）：

```bash
curl -sL https://raw.githubusercontent.com/simonleecs/my-ai-assistant/main/scripts/cli-install.sh | bash
```

设置 API Key（只需一次）：
```bash
export CLAUDE_API_KEY="sk-ant-你的key"
echo 'export CLAUDE_API_KEY="sk-ant-你的key"' >> ~/.bashrc
```

使用：
```bash
ai "帮我找出这个订阅里所有没有锁定的资源组"
az vm list | ai "找出所有停止的 VM 和它们的费用"
az monitor activity-log list | ai "有没有可疑的活动"
cat main.bicep | ai "审查这个 ARM 模板"
```

---

## 💻 Windows PowerShell（本机）

下载安装脚本（只需一次）：
```powershell
Invoke-WebRequest -Uri "https://raw.githubusercontent.com/simonleecs/my-ai-assistant/main/scripts/ai.ps1" -OutFile "$HOME\ai.ps1"
```

设置 API Key（只需一次，重启生效）：
```powershell
[Environment]::SetEnvironmentVariable("CLAUDE_API_KEY", "sk-ant-你的key", "User")
```

使用：
```powershell
.\ai.ps1 "帮我写 Terraform 部署 Azure AKS"
.\ai.ps1 -f error.log "分析这个错误"
aws ec2 describe-instances | .\ai.ps1 "找出所有异常实例"
az vm list | .\ai.ps1 "列出所有 VM 和状态"
```

---

## 🔑 API Key 说明

- 在 https://console.anthropic.com 注册 → 充值最少 $5 USD → 建立 API Key
- Key 格式：`sk-ant-...`
- 每次对话大约消耗 $0.01–0.05，$5 可以用很久
- 不会自动扣钱，用完再充

---

## 功能

- ✅ AWS 多账号、跨区域排错
- ✅ Azure 多订阅管理和排错
- ✅ Terraform 代码生成和审查
- ✅ Python 脚本（boto3、azure-sdk）
- ✅ 根本原因分析 + 完整修复方案
- ✅ 架构设计和 Mermaid 图
- ✅ 文件上传分析（网页版）
- ✅ 中英文皆可
