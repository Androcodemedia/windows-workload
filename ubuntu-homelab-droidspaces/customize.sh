#!/bin/bash
# Ubuntu Server 22.04 homelab untuk Droidspaces: CasaOS (komponen rilis resmi
# IceWhaleTech, diekstrak manual karena installer resminya menuntut
# systemd+Docker berjalan) + Cockpit (repo Ubuntu universe) + Docker/Podman.
set -u
export DEBIAN_FRONTEND=noninteractive
REPORT=/etc/droidspaces-homelab-report.txt
: > "$REPORT"
log() { echo "$*" | tee -a "$REPORT"; }

# Cockpit/Docker/Podman ada di universe Ubuntu
sed -i 's/ main restricted$/ main restricted universe multiverse/' /etc/apt/sources.list 2>/dev/null || true
sed -i 's/ main$/ main universe multiverse/' /etc/apt/sources.list 2>/dev/null || true
grep -q universe /etc/apt/sources.list || \
  sed -i 's/Components: main.*/Components: main restricted universe multiverse/' \
    /etc/apt/sources.list.d/ubuntu.sources 2>/dev/null || true
apt-get update
# Inti wajib: panel Cockpit + alat dasar. Gagal di sini = gagal build.
apt-get install -y --no-install-recommends \
  cockpit htop vim-tiny ca-certificates curl git nano sudo openssh-server \
  smartmontools parted ntfs-3g net-tools udevil samba cifs-utils mergerfs unzip rclone \
  || { log "CORE-FAIL apt inti"; exit 1; }
log "OK cockpit $(dpkg-query -W -f='${Version}' cockpit 2>/dev/null)"

# Docker + Podman (boleh terlewat dengan alasan)
if apt-get install -y --no-install-recommends docker.io docker-compose podman; then
  log "OK docker.io $(dpkg-query -W -f='${Version}' docker.io 2>/dev/null)"
  log "OK podman $(dpkg-query -W -f='${Version}' podman 2>/dev/null)"
else
  log "MISS docker/podman apt gagal"
fi
apt-get install -y --no-install-recommends cockpit-podman \
  && log "OK cockpit-podman" || log "MISS cockpit-podman tidak tersedia"

# iptables-legacy untuk kernel Android (template sudah menyetel; tegaskan lagi)
update-alternatives --set iptables /usr/sbin/iptables-legacy || true
update-alternatives --set ip6tables /usr/sbin/ip6tables-legacy || true

# Override API Docker untuk CasaOS (sama seperti installer resmi v0.4.16)
mkdir -p /etc/systemd/system/docker.service.d
printf '[Service]\nEnvironment=DOCKER_MIN_API_VERSION=1.24\n' \
  > /etc/systemd/system/docker.service.d/override.conf

# --- CasaOS: unduh komponen rilis resmi yang sama dengan installer v0.4.16 ---
ARCH=arm64
BASE=https://github.com
PKGS="
IceWhaleTech/CasaOS-Gateway/releases/download/v0.4.9-alpha4/linux-${ARCH}-casaos-gateway-v0.4.9-alpha4.tar.gz
IceWhaleTech/CasaOS-MessageBus/releases/download/v0.4.4-3-alpha2/linux-${ARCH}-casaos-message-bus-v0.4.4-3-alpha2.tar.gz
IceWhaleTech/CasaOS-UserService/releases/download/v0.4.8/linux-${ARCH}-casaos-user-service-v0.4.8.tar.gz
IceWhaleTech/CasaOS-LocalStorage/releases/download/v0.4.4/linux-${ARCH}-casaos-local-storage-v0.4.4.tar.gz
IceWhaleTech/CasaOS-AppManagement/releases/download/v0.4.10-alpha2/linux-${ARCH}-casaos-app-management-v0.4.10-alpha2.tar.gz
IceWhaleTech/CasaOS/releases/download/v0.4.15/linux-${ARCH}-casaos-v0.4.15.tar.gz
IceWhaleTech/CasaOS-CLI/releases/download/v0.4.4-3-alpha1/linux-${ARCH}-casaos-cli-v0.4.4-3-alpha1.tar.gz
IceWhaleTech/CasaOS-UI/releases/download/v0.4.25/linux-all-casaos-v0.4.25.tar.gz
IceWhaleTech/CasaOS-AppStore/releases/download/v0.4.5/linux-all-appstore-v0.4.5.tar.gz
"
TMP=$(mktemp -d)
casa_ok=1
for p in $PKGS; do
  f="$TMP/$(basename "$p")"
  if curl -fsSL --retry 3 -o "$f" "$BASE/$p"; then
    log "OK unduh $(basename "$p")"
  else
    log "MISS unduh $p"; casa_ok=0
  fi
done
if [ "$casa_ok" = 1 ]; then
  for f in "$TMP"/*.tar.gz; do tar -xzf "$f" -C "$TMP" || casa_ok=0; done
fi
if [ "$casa_ok" = 1 ] && [ -d "$TMP/build/sysroot" ]; then
  mkdir -p "$TMP/build/sysroot/var/lib/casaos"
  (cd "$TMP/build/sysroot" && find . -type f | sed 's|^\.||') \
    > "$TMP/build/sysroot/var/lib/casaos/manifest"
  cp -rf "$TMP/build/sysroot"/* /
  # Skrip setup bawaan (best-effort; sebagian mungkin menuntut systemd berjalan)
  if [ -d "$TMP/build/scripts/setup/script.d" ]; then
    for s in "$TMP/build/scripts/setup/script.d"/*.sh; do
      [ -e "$s" ] || continue
      bash "$s" >>"$REPORT" 2>&1 && log "OK setup $(basename "$s")" \
        || log "MISS setup $(basename "$s") gagal (best-effort)"
    done
  fi
  [ -f /etc/casaos/start.d/register-ui-events.sh ] && \
    chmod +x /etc/casaos/start.d/register-ui-events.sh
  # setup-gateway.sh gagal di build (systemd belum jalan) sebelum mengisi port;
  # isi port bawaan CasaOS sendiri
  if [ -f /etc/casaos/gateway.ini ]; then
    sed -i 's/^port=.*/port=80/' /etc/casaos/gateway.ini
    grep -q '^port=80' /etc/casaos/gateway.ini || echo 'port=80' >> /etc/casaos/gateway.ini
  fi
  curl -fsSL -o /usr/bin/casaos-uninstall https://get.casaos.io/uninstall.sh \
    && chmod +x /usr/bin/casaos-uninstall || log "MISS casaos-uninstall"
  # devmon untuk udevil (seperti installer resmi)
  id devmon >/dev/null 2>&1 || { useradd -M -u 300 devmon; usermod -L devmon; }
  mkdir -p /DATA
  log "OK casaos terpasang $(/usr/bin/casaos -v 2>/dev/null || echo versi-tidak-terbaca)"
  grep -i '^port' /etc/casaos/gateway.ini >>"$REPORT" 2>/dev/null || true
else
  log "MISS casaos gagal dipasang; panel yang tersedia: Cockpit"
fi
rm -rf "$TMP"

# Aktifkan layanan (offline enable; berjalan saat boot di Droidspaces)
for svc in ssh docker containerd cockpit.socket \
           casaos-gateway casaos-message-bus casaos-user-service \
           casaos-local-storage casaos-app-management rclone casaos \
           devmon@devmon smbd; do
  if systemctl enable "$svc" >>"$REPORT" 2>&1; then
    log "OK enable $svc"
  else
    log "MISS enable $svc"
  fi
done

# Tanpa kata sandi bawaan: root terkunci sampai Irham menjalankan passwd
# di terminal Droidspaces. SSH hanya menerima login setelah kata sandi diatur
# atau kunci ditambahkan ke /root/.ssh/authorized_keys.
passwd -l root >/dev/null 2>&1 || true
mkdir -p /root/.ssh && chmod 700 /root/.ssh

dpkg-query -W -f='${Package} ${Version}\n' > /etc/droidspaces-packages.txt
apt-get clean
rm -rf /var/lib/apt/lists/*
log "SELESAI customize homelab"
cat "$REPORT"
