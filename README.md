# SageMath 容器

[![ghcr.io](https://github.com/CCcat8059/sagemath/actions/workflows/docker.yml/badge.svg)](https://github.com/CCcat8059/sagemath/pkgs/container/sagemath)

基於 `sagemath/sagemath:latest` 的開發環境，整合 Jupyter Lab、fish shell 與常用密碼學/數學工具。

## 快速開始（Tailscale，建議）

透過 Tailscale sidecar 接上 tailnet，不對外開放任何埠，只有 tailnet 內的裝置連得到。

1. Tailscale 後台開啟 **MagicDNS** 與 **HTTPS Certificates**，在 Settings → Keys 產生 auth key。
2. `cp .env.example .env`，填入 `TS_AUTHKEY`。
3. `docker compose up -d --build`

完成後開 `https://sagemath.<你的 tailnet>.ts.net` 使用 Jupyter Lab（名稱可用 `.env` 的 `TS_HOSTNAME` 修改）。

- Jupyter 只綁在容器內的 `127.0.0.1:8888`，由 `tailscale serve` 以 HTTPS 轉發。
- 請用 `https://` 開頭的網址；`http://` 沒有轉址，會連線被拒。
- 預設不需登入；想加一層保護就在 `.env` 設 `JUPYTER_TOKEN`。
- `data/tailscale/` 是 Tailscale 節點狀態，刪掉就要重新用 key 加入 tailnet。
- 停止：`docker compose down`。

## 部署機與資料備份

`code/`、`jupyter/`、`data/`（Tailscale 節點狀態）與 `.env` 不進版控，改以 age 加密存到 private repo
`backup-data` 的 `sagemath` 分支（設定在 `backup-data.conf`，金鑰在 `~/.config/age/backup-data.txt`）。
部署機上的專案放在 `~/deploy/sagemath`。

- 更新部署機：在開發機 push `main` 後執行 `scripts/deploy-remote.sh [主機]`（預設 `cccatlab`）。
- 切換部署機：舊機器 `scripts/backup-data.sh push`（停止並推送），新機器 `scripts/backup-data.sh pull`
  （取回並啟動）。兩台不可同時執行。
- 不停機備份一次：`scripts/backup-data.sh snapshot`（內容沒變則略過）。
- 自動備份：部署機執行一次 `scripts/backup-data.sh install-timer`，每 10 分鐘檢查，有改動且安靜 30 分鐘
  （或未推送超過 24 小時）就推送；`journalctl --user -u 'backup-data@*'` 看紀錄。

## 本機模式（不用 Tailscale）

沒有 auth key、或只想在自己電腦上用時：

```bash
docker compose -f docker-compose.local.yml up -d --build
```

瀏覽器打開 `http://localhost:8888`（只綁 `127.0.0.1`，可用 `LOCAL_PORT` 換埠）。
和 Tailscale 版共用 `code/`、`jupyter/` 與容器名稱 `sagemath`，兩者不能同時執行，
切換前先 `docker compose down` 或 `docker compose -f docker-compose.local.yml down`。

也可以直接用 GHCR 的映像：

```bash
docker run -d --name sagemath -p 127.0.0.1:8888:8888 \
  -v ./code:/home/sage/code \
  ghcr.io/cccat8059/sagemath:latest
```

預設沒有 token，請保持只綁 `127.0.0.1`，或加上 `-e JUPYTER_TOKEN=<密碼>`。

## VS Code 連線

1. 安裝 Dev Containers extension
2. F1 → "Dev Containers: Attach to Running Container"
3. 選擇 `sagemath`

或透過 terminal：

```bash
docker exec -it sagemath fish
```

## 功能

- **SageMath 10.10** + Python 3.12
- **Jupyter Lab 4** 搭配繁體中文介面
- **fish shell** + oh-my-posh
- **常用工具**：git, curl, wget, bat, netcat
- **密碼學套件**：pwntools, pycryptodome, gmpy2, ecdsa, fastecdsa
- **Jupyter 擴充**：Execute Time, Code Formatter, Spell Checker, Git, Resource Usage, Nord theme

## 自訂設定

Jupyter Lab 的設定（主題、快捷鍵、workspace 佈局）會保存在 `./jupyter/` 目錄中：

```yaml
volumes:
  - ./jupyter:/home/sage/.jupyter
```

你的程式碼放在 `./code/` 目錄：

```yaml
volumes:
  - ./code:/home/sage/code
```

## 從原始碼建置

```bash
git clone https://github.com/CCcat8059/sagemath.git
cd sagemath
cp .env.example .env   # 填入 TS_AUTHKEY
docker compose up -d --build
```

## Tags

| Tag | 說明 |
|-----|------|
| `latest` | 最新穩定版本 |
| `main` | main 分支最新建置 |
| `vX.Y.Z` | 版本標籤 |

## 連結

- [GitHub Repository](https://github.com/CCcat8059/sagemath)
- [Package Page](https://github.com/CCcat8059/sagemath/pkgs/container/sagemath)
