# Perspectiv — Deployment Guide

This guide walks through deploying Perspectiv on a single Linux host
using the official Docker images. The resulting stack is a complete
network monitoring platform with TLS, automatic certificate renewal,
and built-in backups.

---

## 1. Prerequisites

### Hardware sizing

Match your expected fleet size to one of the following tiers. Larger
fleets should use the split-tier deployment pattern (separate Perspectiv
and PostgreSQL hosts) — contact support for guidance.

| Tier | Devices | vCPUs | RAM | Disk | Notes |
|------|---------|-------|-----|------|-------|
| **Small** | Up to 500 | 2 | 8 GB | 100 GB SSD | Evaluation / small office |
| **Medium** | Up to 2,000 | 4 | 16 GB | 200 GB SSD | Typical SMB deployment |
| **Large** | 2,000 – 5,000 | 8 | 32 GB | 500 GB SSD | Split-tier recommended |

### Software

- **Ubuntu 22.04 LTS or 24.04 LTS** (other modern Linux distros work; these are tested)
- **Docker Engine 24+** with the compose plugin
- Outbound internet access on :443 (Let's Encrypt, image pulls)
- Inbound :80 + :443 reachable publicly (for Let's Encrypt HTTP-01)

Install Docker if not already present:

```bash
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker $USER   # log out/in after this
```

### DNS

Point an A record at your deployment host **before** starting the stack.
Let's Encrypt's certificate issuance will fail if the hostname doesn't
already resolve to this box.

```
monitor.acme-corp.com.   A    203.0.113.42    (your public IP)
```

---

## 2. Install

```bash
# 1. Clone the deployment repo
git clone https://github.com/perspectiv-net/perspectiv-deploy.git
cd perspectiv-deploy

# 2. Configure
cp .env.example .env
vim .env                        # fill in hostname, email, DB password

# 3. Start
docker compose up -d

# 4. Watch startup (first boot takes ~90 s — image pull + DB init)
docker compose logs -f perspectiv
```

When you see `[100%] Ready.` in the logs, browse to your configured
hostname over HTTPS:

```
https://monitor.acme-corp.com
```

Default login on a fresh install:

```
Username:  admin
Password:  admin123
```

Change this immediately via Settings → Users.

---

## 3. Post-install configuration

### Change the default admin password

Log in → top-right menu → Settings → Users → Edit `admin` → New password.

### Add your first monitored device

Devices → Add Device → fill in hostname / IP and SNMP credentials.
Polling begins within 60 seconds.

### Configure SMTP (for alert emails)

Settings → SMTP → Server / Port / Username / Password / TLS.
Test with the "Send test email" button.

### Apply your license key (if applicable)

Settings → License → paste key → Save.

---

## 4. Daily operations

### Backups

The `scripts/backup.sh` utility dumps the database to
`./backups/perspectiv-<timestamp>.dump`.

For daily automated backups with 14-day retention, add to `/etc/crontab`:

```cron
30 2 * * *  cd /opt/perspectiv-deploy && ./scripts/backup.sh && \
            find ./backups -name '*.dump' -mtime +14 -delete
```

Test restore periodically using `scripts/restore.sh <path-to-dump>`.
Restore drops and recreates the database — take a safety backup first.

### Upgrades

```bash
# To latest stable:
./scripts/upgrade.sh

# To a specific version:
./scripts/upgrade.sh v1.2.0
```

The upgrade script takes a backup, pulls the new image, runs any
startup migrations, and waits for the app to report healthy. Rolling
back is just another `upgrade.sh <older-version>`.

### Monitoring the monitor

The container exposes a health endpoint:

```bash
curl -sf https://monitor.acme-corp.com/healthz | jq
```

A `200 OK` with `{"status":"ok"}` means the app is serving requests
and has a live DB connection.

For systemd-level monitoring, wrap docker compose status in a shell
script that exits non-zero on unhealthy:

```bash
#!/usr/bin/env bash
docker compose -f /opt/perspectiv-deploy/docker-compose.yml ps \
    --format json | jq -e '.[] | select(.Health=="unhealthy")' >/dev/null
[[ $? -eq 1 ]]                    # jq exits 1 when no match → healthy
```

---

## 5. Agent installation (remote sites)

For sites you want to monitor from the far side of a firewall, install
the agent on a small Linux VM or Windows host at that site.

Download the appropriate binary from the latest release:

- **Linux**: `perspectiv-agent-linux-x86_64.tar.gz`
- **Windows**: `perspectiv-agent-windows-x86_64.zip`

Get them at: `https://github.com/perspectiv-net/perspectiv/releases/latest`
or from your `download.perspectiv.net` distribution URL.

Install:

```bash
# Linux
tar -xzf perspectiv-agent-linux-x86_64.tar.gz
cd perspectiv-agent
sudo ./install-linux.sh \
    --server https://monitor.acme-corp.com \
    --api-key "paste-from-Settings-Agents-AddAgent"
```

The agent runs as a systemd service and reports back to your central
Perspectiv every 60 seconds.

---

## 6. Troubleshooting

### Certificate issuance fails

```
level=error msg="Unable to obtain ACME certificate"
```

Causes, in order of likelihood:

1. **DNS not propagated** — `dig +short monitor.acme-corp.com` must
   return your server's public IP. Wait 5 minutes after adding the
   record, or force flush caches.
2. **Port 80 blocked upstream** — Let's Encrypt connects to your
   server on :80 for the HTTP-01 challenge. Test from outside:
   `curl -v http://monitor.acme-corp.com/.well-known/`. If that
   times out, check firewall / security group rules.
3. **Rate limit** — Let's Encrypt allows ~5 issuance attempts per
   hostname per hour. Wait and retry.

### App container restarting

```bash
docker compose logs --tail=200 perspectiv
```

The most common startup failure is a database connectivity issue. If
you see `psycopg2.OperationalError`, double-check `POSTGRES_PASSWORD`
in `.env` matches the password the postgres container was initialised
with. If they got out of sync, the fastest path is:

```bash
docker compose down -v              # ⚠️  DROPS ALL DATA
docker compose up -d                # fresh DB with current .env creds
```

For existing data you want to keep, `ALTER USER perspectiv_user WITH
PASSWORD '...'` inside the postgres container is the non-destructive
fix.

### Pool connection warnings

```
WARNING database.pg_pool — PG pool cap 100 exceeded
```

Expected on the largest deployments during dashboard traffic spikes.
If you see these consistently on a sized-down VM, bump memory by one
tier — the pool cap auto-scales with hardware but the Perspectiv
container is conservative by default.

---

## 7. Uninstall

```bash
# Stop and remove containers, networks, and all data (⚠️ destructive)
docker compose down -v

# Remove the deploy directory
cd .. && rm -rf perspectiv-deploy
```

---

## 8. Support

- **Documentation**: https://docs.perspectiv.net
- **Community**: https://support.perspectiv.net
- **Commercial support**: support@perspectiv.net
- **Status page**: https://status.perspectiv.net

Report bugs or feature requests via the support portal with your
deployment ID (Settings → About → Deployment ID) attached to the
ticket.
