# Ubuntu 单机部署

以下命令以 Ubuntu Server 24.04 LTS 为基线。示例域名为 `sync.example.com`，在配置文件和验收命令中替换为实际域名。DNS 指向服务器，并放行公网 TCP 80 和 443。Gunicorn 监听回环地址，Caddy 提供对外 HTTPS。

## 安装服务

从开发机的仓库根目录把服务源码传到自己的 Ubuntu 登录账号。替换 `USER@SERVER`。

```bash
rsync -av --exclude='.venv/' --exclude='__pycache__/' --exclude='db.sqlite3*' \
  services/sync/ USER@SERVER:~/doudo-sync-release/
```

在 Ubuntu 上安装系统包和 `uv`。如果已有 `/usr/local/bin/uv`，跳过下面安装和复制 `uv` 的两条命令。

```bash
sudo apt update
sudo apt install ca-certificates caddy curl openssl python3 python3-venv rsync sqlite3
curl -LsSf https://astral.sh/uv/install.sh | sh
sudo install -m 0755 "$HOME/.local/bin/uv" /usr/local/bin/uv
getent passwd doudo-sync >/dev/null || \
  sudo useradd --system --user-group --no-create-home --shell /usr/sbin/nologin doudo-sync
sudo install -d -m 0755 /opt/doudo-sync
sudo rsync -a --chown=root:root "$HOME/doudo-sync-release/" /opt/doudo-sync/
sudo /usr/local/bin/uv sync --locked --python /usr/bin/python3 --project /opt/doudo-sync
```

首次安装时创建环境文件。用 `openssl rand -hex 32` 生成随机密钥，将输出填入 `DOUDO_SECRET_KEY`，然后修改 `DOUDO_ALLOWED_HOSTS`。后续更新保留现有密钥。

```bash
sudo test -f /etc/doudo-sync.env || sudo install -m 0600 \
  /opt/doudo-sync/deploy/ubuntu/doudo-sync.env.example /etc/doudo-sync.env
sudoedit /etc/doudo-sync.env
sudo install -m 0644 /opt/doudo-sync/deploy/ubuntu/doudo-sync.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now doudo-sync.service
```

systemd 创建 `/var/lib/doudo-sync/`，并在启动服务前执行数据库迁移。使用以下命令交互式建号。

```bash
sudo systemd-run --collect --wait --pty --uid=doudo-sync \
  --property=EnvironmentFile=/etc/doudo-sync.env --working-directory=/opt/doudo-sync \
  /opt/doudo-sync/.venv/bin/python manage.py create_account zhangsan
```

## 接入域名并验收

把 `Caddyfile.example` 的站点块加到 `/etc/caddy/Caddyfile`，保留已有站点，并替换域名。重新加载后从客户端网络访问健康检查。

```bash
sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
sudo systemctl reload caddy
curl --fail --show-error https://sync.example.com/healthz
sudo journalctl -u doudo-sync.service -n 50 --no-pager
```

健康接口应返回 `{"ok": true}`。接着使用两个独立设备令牌完成一次推送和拉取，可按 [服务端 API 说明](../../README.md) 构造请求。

## 更新与备份

先做在线备份，再停止服务。同步新版源码、执行 `uv sync --locked` 后重新启动服务。systemd 在每次启动时运行迁移。

```bash
sudo install -d -m 0700 /var/backups/doudo-sync
sudo sh -c 'umask 077; sqlite3 /var/lib/doudo-sync/db.sqlite3 ".backup /var/backups/doudo-sync/db-$(date +%Y%m%d-%H%M%S).sqlite3"'
```

将备份复制到另一台机器或对象存储，定期在测试环境恢复。数据库文件和 `/etc/doudo-sync.env` 一起保管。恢复旧数据库后，客户端从 `since=0` 重新拉取，并保留本地待提交变更。
