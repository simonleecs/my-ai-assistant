# ============================================================
# Simon's AI Assistant - 一键安装脚本 (Windows PowerShell)
# ============================================================

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Simon's AI Assistant - Setup (Windows)" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan

# 检查 Docker Desktop
$docker = Get-Command docker -ErrorAction SilentlyContinue
if (-not $docker) {
    Write-Host "❌ Docker 未安装！" -ForegroundColor Red
    Write-Host ""
    Write-Host "请先安装 Docker Desktop:" -ForegroundColor Yellow
    Write-Host "  https://www.docker.com/products/docker-desktop/"
    Write-Host ""
    Write-Host "安装后重新运行此脚本" -ForegroundColor Yellow
    exit 1
}

Write-Host "✅ Docker 已就绪" -ForegroundColor Green

# 创建 .env 文件
if (-not (Test-Path ".env")) {
    Copy-Item ".env.example" ".env"
    Write-Host ""
    Write-Host "⚠️  请先填写 API Keys!" -ForegroundColor Yellow
    Write-Host "   打开文件: .env" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "至少需要一个免费 API Key:" -ForegroundColor Cyan
    Write-Host "  GROQ_API_KEY   -> https://console.groq.com (推荐，免费)"
    Write-Host "  GEMINI_API_KEY -> https://aistudio.google.com/app/apikey (免费)"
    Write-Host ""
    
    # 自动打开 .env 文件
    notepad .env
    Read-Host "填好 API Key 保存后，按 Enter 继续..."
}

# 启动服务
Write-Host "🚀 启动所有服务..." -ForegroundColor Cyan
docker compose pull
docker compose up -d

Write-Host ""
Write-Host "============================================" -ForegroundColor Green
Write-Host "  ✅ 安装完成！" -ForegroundColor Green
Write-Host "============================================" -ForegroundColor Green
Write-Host ""
Write-Host "🌐 打开浏览器访问: http://localhost:3000" -ForegroundColor Cyan
Write-Host ""
Write-Host "首次使用请注册账号（第一个注册的是管理员）" -ForegroundColor Yellow
Write-Host ""

# 自动打开浏览器
Start-Process "http://localhost:3000"
