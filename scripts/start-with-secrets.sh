#!/bin/bash
# 启动脚本：注入 Secrets 并启动/重启服务
# 用法: DASHSCOPE_API_KEY=xxx NGROK_AUTHTOKEN=xxx ./scripts/start-with-secrets.sh
# 或者在 Cursor Cloud Agent 新会话中直接运行（Secrets 自动注入）
set -e

WORKSPACE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCKER_DIR="$WORKSPACE_DIR/docker"
ENV_FILE="$DOCKER_DIR/.env"

echo "=== Coze Studio 启动脚本 ==="

# 确保 Docker 守护进程在运行
if ! sudo docker info &>/dev/null 2>&1; then
  echo "启动 Docker 守护进程..."
  sudo mkdir -p /etc/docker
  if [ ! -f /etc/docker/daemon.json ]; then
    echo '{"storage-driver": "vfs"}' | sudo tee /etc/docker/daemon.json
  fi
  sudo nohup containerd 2>&1 &
  sleep 5
  sudo nohup dockerd 2>&1 &
  sleep 10
fi

# 修复 iptables（容器间网络必需）
sudo iptables-legacy -P FORWARD ACCEPT 2>/dev/null || sudo iptables -P FORWARD ACCEPT 2>/dev/null || true

# 注入 DASHSCOPE_API_KEY
if [ -n "$DASHSCOPE_API_KEY" ]; then
  echo "注入 DASHSCOPE_API_KEY..."
  sed -i "s|^export OPENAI_EMBEDDING_API_KEY=.*|export OPENAI_EMBEDDING_API_KEY=\"${DASHSCOPE_API_KEY}\"|" "$ENV_FILE"
  sed -i "s|^export MODEL_API_KEY_0=.*|export MODEL_API_KEY_0=\"${DASHSCOPE_API_KEY}\"|" "$ENV_FILE"
  sed -i "s|^export BUILTIN_CM_OPENAI_API_KEY=.*|export BUILTIN_CM_OPENAI_API_KEY=\"${DASHSCOPE_API_KEY}\"|" "$ENV_FILE"
  echo "DASHSCOPE_API_KEY 已写入 .env"
else
  echo "警告: DASHSCOPE_API_KEY 未设置，AI 功能将不可用"
fi

# 启动/重启服务
echo "启动 Docker Compose 服务..."
cd "$DOCKER_DIR"
sudo docker compose up -d

# 等待服务就绪
echo "等待服务就绪..."
sleep 15

echo "服务状态:"
sudo docker compose ps --format "table {{.Name}}\t{{.Status}}"

# 配置并启动 ngrok
if [ -n "$NGROK_AUTHTOKEN" ]; then
  echo ""
  echo "配置 ngrok 隧道..."
  ngrok config add-authtoken "$NGROK_AUTHTOKEN"
  
  # 后台启动 ngrok
  pkill ngrok 2>/dev/null || true
  sleep 1
  nohup ngrok http 8888 --log=stdout > /tmp/ngrok.log 2>&1 &
  sleep 5
  
  # 获取公网 URL
  NGROK_URL=$(curl -s http://localhost:4040/api/tunnels 2>/dev/null | python3 -c "
import json, sys
try:
    data = json.load(sys.stdin)
    tunnels = data.get('tunnels', [])
    for t in tunnels:
        if t.get('proto') == 'https':
            print(t['public_url'])
            break
    else:
        if tunnels:
            print(tunnels[0]['public_url'])
except:
    pass
" 2>/dev/null)

  if [ -n "$NGROK_URL" ]; then
    echo ""
    echo "========================================"
    echo " Coze Studio 公网访问地址:"
    echo " $NGROK_URL"
    echo "========================================"
  else
    echo "获取 ngrok URL 失败，请检查 /tmp/ngrok.log"
    cat /tmp/ngrok.log | tail -20
  fi
else
  echo "警告: NGROK_AUTHTOKEN 未设置，跳过 ngrok 配置"
  HOST_IP=$(hostname -I | awk '{print $1}')
  echo "本地访问地址: http://${HOST_IP}:8888"
fi
