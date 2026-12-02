#!/bin/bash
# ============================================================
# Simon's AI Assistant - 一键安装脚本 (Linux/Mac/WSL)
# ============================================================

set -e

echo "============================================"
echo "  Simon's AI Assistant - Setup"
echo "============================================"

# 检查 Docker
if ! command -v docker &> /dev/null; then
    echo "❌ Docker 未安装，正在安装..."
    curl -fsSL https://get.docker.com | sh
    sudo usermod -aG docker $USER
    echo "✅ Docker 安装完成，请重新登入再运行此脚本"
    exit 1
fi

# 检查 Docker Compose
if ! command -v docker compose &> /dev/null; then
    echo "❌ Docker Compose 未安装，正在安装..."
    sudo apt-get install -y docker-compose-plugin 2>/dev/null || \
    sudo yum install -y docker-compose-plugin 2>/dev/null || \
    echo "请手动安装 Docker Compose"
fi

echo "✅ Docker 已就绪"

# 创建 .env 文件
if [ ! -f .env ]; then
    cp .env.example .env
    echo ""
    echo "⚠️  请编辑 .env 文件，填入你的 API Keys："
    echo "   nano .env"
    echo ""
    echo "至少填一个免费的 API Key 才能使用："
    echo "  - GROQ_API_KEY    -> https://console.groq.com (推荐)"
    echo "  - GEMINI_API_KEY  -> https://aistudio.google.com/app/apikey"
    echo ""
    read -p "按 Enter 继续（或 Ctrl+C 先去填 API Key）..."
fi

# 启动服务
echo "🚀 启动所有服务..."
docker compose pull
docker compose up -d

echo ""
echo "============================================"
echo "  ✅ 安装完成！"
echo "============================================"
echo ""
echo "🌐 网页界面:  http://localhost:3000"
echo "🔧 LiteLLM:   http://localhost:4000"
echo ""
echo "首次使用请在网页界面注册账号"
echo ""
