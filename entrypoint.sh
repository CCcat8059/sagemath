#!/bin/bash
sudo mkdir -p /home/sage/.jupyter/lab/user-settings
sudo mkdir -p /home/sage/.jupyter/lab/workspaces
sudo chown -R sage:sage /home/sage/.jupyter

# JUPYTER_IP：單獨 docker run 時用 0.0.0.0；搭配 tailscale sidecar 時只綁 127.0.0.1
# JUPYTER_TOKEN：留空代表不需登入
# allow_remote_access：綁 127.0.0.1 時 Jupyter 會擋掉非 localhost 的 Host，
#   但 tailscale serve 會保留 <名稱>.<tailnet>.ts.net 的 Host，所以要打開
exec jupyter lab \
    --ip="${JUPYTER_IP:-0.0.0.0}" \
    --port=8888 \
    --no-browser \
    --IdentityProvider.token="${JUPYTER_TOKEN:-}" \
    --ServerApp.trust_xheaders=True \
    --ServerApp.allow_remote_access=True
