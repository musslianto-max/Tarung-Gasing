#!/usr/bin/env bash
# Pemasang server Gasing Dewata untuk Ubuntu atau Debian.
# Pakai:  bash pasang.sh            (alamat otomatis, tanpa domain)
#         bash pasang.sh nama.domain (memakai domain sendiri)
set -euo pipefail
REPO=https://github.com/musslianto-max/Tarung-Gasing.git
D=/opt/gasing; DOMAIN=${1:-}
kata(){ printf '\n\033[1;35m== %s\033[0m\n' "$*"; }
gagal(){ printf '\n\033[1;31mBerhenti: %s\033[0m\n' "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || gagal "jalankan sebagai root"
command -v systemctl >/dev/null && [ -d /run/systemd/system ] || gagal "VPS ini tidak memakai systemd"
command -v apt-get >/dev/null || gagal "skrip ini hanya untuk Ubuntu atau Debian"
[[ -z $DOMAIN || $DOMAIN =~ ^[A-Za-z0-9]([A-Za-z0-9-]*\.)+[A-Za-z]{2,}$ ]] || gagal "nama domain tidak sah: $DOMAIN"
case $(uname -m) in x86_64) A=x64 G=amd64;; aarch64) A=arm64 G=arm64;; *) gagal "jenis prosesor $(uname -m) belum didukung";; esac

kata "1/5 Memasang kebutuhan dasar"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq; apt-get install -y -qq curl git ca-certificates xz-utils iproute2 >/dev/null
id gasing >/dev/null 2>&1 || useradd --system --home-dir $D --shell /usr/sbin/nologin gasing
mkdir -p $D/bin $D/caddy

kata "2/5 Memasang Node.js"
if ! [ -x $D/node/bin/node ]; then
  T=$(mktemp -d); U=https://nodejs.org/dist/latest-v22.x
  curl -fsSL $U/SHASUMS256.txt -o "$T/sum"
  F=$(grep -o "node-v[0-9.]*-linux-$A.tar.xz" "$T/sum" | head -1); [ -n "$F" ] || gagal "berkas Node.js tidak ditemukan"
  curl -fsSL "$U/$F" -o "$T/$F"
  (cd "$T" && grep " $F\$" sum | sha256sum -c --quiet) || gagal "berkas Node.js rusak, coba ulangi"
  rm -rf $D/node; mkdir -p $D/node; tar -xJf "$T/$F" -C $D/node --strip-components=1; rm -rf "$T"
fi

kata "3/5 Mengambil game"
chown gasing:gasing $D
if [ -d $D/web/.git ]; then runuser -u gasing -- git -C $D/web fetch -q --depth 1 origin main; runuser -u gasing -- git -C $D/web reset -q --hard origin/main
else rm -rf $D/web; runuser -u gasing -- git clone -q --depth 1 --branch main $REPO $D/web; fi
install -m 644 $D/web/server/server.cjs $D/server.cjs

cat > /etc/systemd/system/gasing.service <<U
[Unit]
Description=Gasing Dewata
After=network-online.target
Wants=network-online.target
[Service]
User=gasing
Environment=WEB=$D/web PORT=8090 HOST=127.0.0.1
ExecStart=$D/node/bin/node $D/server.cjs
Restart=always
RestartSec=2
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
LimitNOFILE=8192
[Install]
WantedBy=multi-user.target
U
cat > /etc/systemd/system/gasing-perbarui.service <<U
[Unit]
Description=Ambil versi terbaru Gasing Dewata
[Service]
Type=oneshot
User=gasing
ExecStart=/bin/sh -c 'git -C $D/web fetch -q --depth 1 origin main && git -C $D/web reset -q --hard origin/main'
U
cat > /etc/systemd/system/gasing-perbarui.timer <<U
[Unit]
Description=Ambil versi terbaru Gasing Dewata tiap 5 menit
[Timer]
OnBootSec=1min
OnUnitActiveSec=5min
[Install]
WantedBy=timers.target
U
systemctl daemon-reload; systemctl enable -q gasing gasing-perbarui.timer; systemctl restart gasing gasing-perbarui.timer
for _ in $(seq 20); do curl -fs http://127.0.0.1:8090/sehat >/dev/null && break; sleep 1; done
curl -fs http://127.0.0.1:8090/sehat >/dev/null || { journalctl -u gasing -n 20 --no-pager; gagal "server game tidak mau menyala"; }

kata "4/5 Menyiapkan alamat dengan HTTPS"
JALUR=
systemctl disable -q --now gasing-web gasing-terowongan 2>/dev/null || true
IP=$(curl -4fsS --max-time 15 https://api.ipify.org || true)
ALAMAT=${DOMAIN:-${IP//./-}.sslip.io}
pasang_caddy(){ [ -x $D/bin/caddy ] && return 0; curl -fsSL "https://caddyserver.com/api/download?os=linux&arch=$G" -o $D/bin/caddy.baru && chmod 755 $D/bin/caddy.baru && $D/bin/caddy.baru version >/dev/null && mv $D/bin/caddy.baru $D/bin/caddy; }
pasang_cf(){ [ -x $D/bin/cloudflared ] && return 0; curl -fsSL "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-$G" -o $D/bin/cloudflared.baru && chmod 755 $D/bin/cloudflared.baru && $D/bin/cloudflared.baru --version >/dev/null && mv $D/bin/cloudflared.baru $D/bin/cloudflared; }
if ss -ltnH | awk '{print $4}' | grep -E '[:.](80|443)$' >/dev/null; then echo "Port 80 atau 443 sudah dipakai program lain, jadi kupakai terowongan."
elif [ -n "$IP" ] && pasang_caddy; then
  printf '%s {\n\treverse_proxy 127.0.0.1:8090\n}\n' "$ALAMAT" > $D/Caddyfile; chown -R gasing:gasing $D/caddy
  cat > /etc/systemd/system/gasing-web.service <<U
[Unit]
Description=Pintu HTTPS Gasing Dewata
After=network-online.target gasing.service
Wants=network-online.target
[Service]
User=gasing
Environment=XDG_DATA_HOME=$D/caddy XDG_CONFIG_HOME=$D/caddy HOME=$D/caddy
ExecStart=$D/bin/caddy run --config $D/Caddyfile --adapter caddyfile
Restart=always
RestartSec=3
AmbientCapabilities=CAP_NET_BIND_SERVICE
NoNewPrivileges=true
[Install]
WantedBy=multi-user.target
U
  if command -v ufw >/dev/null && ufw status | grep "Status: active" >/dev/null; then ufw allow 80/tcp >/dev/null; ufw allow 443/tcp >/dev/null; fi
  systemctl daemon-reload; systemctl enable -q --now gasing-web
  echo "Meminta sertifikat untuk $ALAMAT, paling lama 90 detik…"
  for _ in $(seq 30); do curl -fs --max-time 5 --resolve "$ALAMAT:443:127.0.0.1" "https://$ALAMAT/sehat" >/dev/null 2>&1 && { JALUR=web; break; }; sleep 3; done
  [ -n "$JALUR" ] || { echo "Port 80 dan 443 tidak bisa dicapai dari luar. Ini biasa pada VPS NAT."; systemctl disable -q --now gasing-web; }
fi
if [ -z "$JALUR" ]; then
  echo "Memakai Cloudflare Tunnel…"
  pasang_cf || gagal "Cloudflare Tunnel tidak bisa diunduh, coba ulangi"
  cat > /etc/systemd/system/gasing-terowongan.service <<U
[Unit]
Description=Terowongan Gasing Dewata
After=network-online.target gasing.service
Wants=network-online.target
[Service]
User=gasing
ExecStart=$D/bin/cloudflared tunnel --no-autoupdate --url http://127.0.0.1:8090
Restart=always
RestartSec=5
NoNewPrivileges=true
[Install]
WantedBy=multi-user.target
U
  systemctl daemon-reload; systemctl enable -q gasing-terowongan; systemctl restart gasing-terowongan; JALUR=terowongan
fi

kata "5/5 Memeriksa"
cat > /usr/local/bin/gasing-alamat <<'U'
#!/bin/sh
# Menampilkan alamat game yang sedang aktif
if systemctl is-active -q gasing-web; then echo "https://$(head -1 /opt/gasing/Caddyfile | cut -d' ' -f1)/"
else M=$(systemctl show -p InvocationID --value gasing-terowongan); journalctl _SYSTEMD_INVOCATION_ID="$M" --no-pager -o cat | grep -o 'https://[a-z0-9-]*\.trycloudflare\.com' | tail -1; fi
U
chmod 755 /usr/local/bin/gasing-alamat
for _ in $(seq 20); do L=$(gasing-alamat || true); [ -n "$L" ] && break; sleep 2; done
[ -n "${L:-}" ] || { journalctl -u gasing-terowongan -n 20 --no-pager; gagal "alamat belum didapat, kirim tulisan di atas ke Claude"; }
printf '\n\033[1;32mSELESAI. Buka di HP:\n\n   %s\n\033[0m\n' "$L"
[ $JALUR = web ] || echo "Alamat ini berubah kalau VPS dinyalakan ulang. Lihat yang terbaru dengan mengetik: gasing-alamat"
