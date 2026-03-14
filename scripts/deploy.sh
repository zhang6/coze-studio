#!/bin/bash
# Coze Studio 部署脚本
# 用法: ./scripts/deploy.sh
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DOCKER_DIR="$WORKSPACE_DIR/docker"

echo "=== Coze Studio 部署脚本 ==="

# 1. 检查并安装 Docker
if ! command -v docker &>/dev/null; then
  echo "[1/5] 安装 Docker..."
  sudo apt-get update -qq
  sudo apt-get install -y -qq ca-certificates curl gnupg
  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  sudo chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
    $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
  sudo apt-get update -qq
  sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  echo "[1/5] Docker 安装完成"
else
  echo "[1/5] Docker 已安装: $(docker --version 2>/dev/null || sudo docker --version)"
fi

# 2. 启动 Docker 守护进程（使用 vfs 驱动以兼容容器环境）
echo "[2/5] 启动 Docker 守护进程..."
if ! sudo docker info &>/dev/null 2>&1; then
  sudo mkdir -p /etc/docker
  if [ ! -f /etc/docker/daemon.json ]; then
    echo '{"storage-driver": "vfs"}' | sudo tee /etc/docker/daemon.json
  fi
  # 启动 containerd
  sudo nohup containerd 2>&1 &
  sleep 5
  # 启动 dockerd
  sudo nohup dockerd 2>&1 &
  sleep 10
  echo "[2/5] Docker 守护进程已启动"
else
  echo "[2/5] Docker 守护进程已在运行"
fi

# 3. 修复 iptables FORWARD 策略（容器网络通信必需）
echo "[3/5] 配置网络规则..."
sudo iptables-legacy -P FORWARD ACCEPT 2>/dev/null || sudo iptables -P FORWARD ACCEPT 2>/dev/null || true
echo "[3/5] 网络规则已配置"

# 4. 配置环境变量
echo "[4/5] 配置环境变量..."
if [ ! -f "$DOCKER_DIR/.env" ]; then
  cp "$DOCKER_DIR/.env.example" "$DOCKER_DIR/.env"
  # 开启远程访问
  sed -i 's/export WEB_LISTEN_ADDR="127.0.0.1:8888"/export WEB_LISTEN_ADDR="0.0.0.0:8888"/' "$DOCKER_DIR/.env"
  echo "[4/5] .env 文件已从 .env.example 创建，请配置 AI 模型 API 密钥后重启服务"
else
  echo "[4/5] .env 文件已存在，跳过"
fi

# 5. 启动服务
echo "[5/5] 启动 Docker Compose 服务..."
cd "$DOCKER_DIR"
sudo docker compose pull
sudo docker compose up -d

echo ""
echo "=== 部署完成 ==="
echo "服务状态:"
sudo docker compose ps
echo ""
echo "访问地址: http://$(hostname -I | awk '{print $1}'):8888"
echo ""
echo "注意: 若要使用 AI 功能，请编辑 docker/.env 文件，配置以下参数："
echo "  - MODEL_PROTOCOL_0, MODEL_ID_0, MODEL_API_KEY_0, MODEL_BASE_URL_0"
echo "  - EMBEDDING_TYPE 及对应的 API 密钥"
echo "  配置完成后运行: cd docker && sudo docker compose restart coze-server"
