# SageMath 容器

[![ghcr.io](https://github.com/CCcat8059/sagemath/actions/workflows/docker.yml/badge.svg)](https://github.com/CCcat8059/sagemath/pkgs/container/sagemath)

基於 `sagemath/sagemath:latest` 的開發環境，整合 Jupyter Lab、fish shell 與常用密碼學/數學工具。

## 快速開始

```bash
docker run -d --name sagemath -p 8888:8888 \
  -v ./code:/home/sage/code \
  ghcr.io/cccat8059/sagemath:latest
```

瀏覽器打開 `http://localhost:8888` 即可使用 Jupyter Lab。

## 使用方式

### 啟動 Jupyter Lab

```bash
docker compose up -d
# 或
docker run -d --name sagemath -p 8888:8888 \
  ghcr.io/cccat8059/sagemath:latest
```

### VS Code 連線

1. 安裝 Dev Containers extension
2. F1 → "Dev Containers: Attach to Running Container"
3. 選擇 `sagemath`

或透過 terminal：

```bash
docker exec -it sagemath fish
```

## 功能

- **SageMath 10.9** + Python 3.12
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
docker compose build
docker compose up -d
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
