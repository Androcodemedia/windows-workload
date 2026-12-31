#!/bin/sh
# Custom packages for OpenWrt Droidspaces rootfs (based on upstream
# Droidspaces-rootfs-builder OpenWrt-24.10-Minimal template, fw3/iptables-legacy).
# Core packages must install or the build fails; optional tools are recorded.
REPORT=/etc/droidspaces-custom-report.txt
: > "$REPORT"
log() { echo "$*" | tee -a "$REPORT"; }

try_install() {
  label="$1"; shift
  if opkg install "$@" >>/tmp/opkg-custom.log 2>&1; then
    log "OK   $label ($*)"
  else
    log "MISS $label ($*)"
    tail -4 /tmp/opkg-custom.log | sed 's/^/     opkg: /' >> "$REPORT"
  fi
}

opkg update >>/tmp/opkg-custom.log 2>&1 || true

# --- Core: LuCI + OpenClash (iptables/fw3) dependencies ---
try_install "luci" luci luci-ssl luci-compat
try_install "openclash-deps" bash curl ca-bundle unzip ip-full ruby ruby-yaml ipset kmod-tun kmod-inet-diag
try_install "iptables-mod-tproxy" iptables-mod-tproxy
try_install "iptables-mod-extra" iptables-mod-extra
# dnsmasq-full replaces dnsmasq (OpenClash needs nftset/ipset support)
if opkg install --force-overwrite dnsmasq-full >>/tmp/opkg-custom.log 2>&1; then
  log "OK   dnsmasq-full"
else
  opkg remove dnsmasq >>/tmp/opkg-custom.log 2>&1 || true
  try_install "dnsmasq-full" dnsmasq-full
fi

# --- WireGuard ---
try_install "wireguard" wireguard-tools luci-proto-wireguard

# --- Big optional tools early (before third-party feeds) ---
try_install "tailscale" tailscale
try_install "adguardhome" adguardhome
if ! opkg list-installed | grep -q '^adguardhome '; then
  # 24.10.7 feed file download fails; fall back to official rolling 24.10 feed ipk
  if wget -qO /tmp/adguardhome.ipk https://downloads.openwrt.org/releases/packages-24.10/aarch64_generic/packages/adguardhome_0.107.57-r1_aarch64_generic.ipk; then
    try_install "adguardhome (ipk feed packages-24.10)" /tmp/adguardhome.ipk
  else
    log "MISS adguardhome (ipk fallback download failed)"
  fi
fi
try_install "samba4" samba4-server luci-app-samba4
try_install "yq (nikki dep)" yq

# --- Vantage theme + dashboard (official signed 24.10 feed) ---
key=/tmp/vantage-24.10.usign.pub
if wget -qO "$key" https://anothadev.github.io/luci-theme-vantage/vantage-24.10.usign.pub \
   && echo "427da4a0b83a258f831f18b5408fd91101b8ac8d34a7d7a4011670d3b8c6d5ba  $key" | sha256sum -c - >>/tmp/opkg-custom.log 2>&1; then
  opkg-key add "$key" >>/tmp/opkg-custom.log 2>&1 || true
  grep -q vantage /etc/opkg/customfeeds.conf 2>/dev/null || \
    echo 'src/gz vantage https://anothadev.github.io/luci-theme-vantage/24.10' >> /etc/opkg/customfeeds.conf
  opkg update >>/tmp/opkg-custom.log 2>&1 || true
  try_install "vantage" luci-theme-vantage luci-app-vantage
else
  log "MISS vantage (feed key download/verify failed)"
fi
if [ -d /www/luci-static/vantage ]; then
  uci set luci.main.mediaurlbase='/luci-static/vantage' 2>/dev/null && uci commit luci
  log "OK   vantage set as default LuCI theme"
fi

# --- OpenClash (official release ipk) ---
oc_url=$(curl -fsSL https://api.github.com/repos/vernesong/OpenClash/releases/latest 2>/dev/null \
  | jsonfilter -e '@.assets[*].browser_download_url' 2>/dev/null | grep '\.ipk$' | head -1)
if [ -n "$oc_url" ] && curl -fsSL -o /tmp/openclash.ipk "$oc_url"; then
  log "OpenClash ipk: $oc_url"
  try_install "openclash" /tmp/openclash.ipk
else
  log "MISS openclash (release ipk download failed)"
fi
# Mihomo core for OpenClash (arm64), best effort
mkdir -p /etc/openclash/core
core_url=$(curl -fsSL https://api.github.com/repos/MetaCubeX/mihomo/releases/latest 2>/dev/null \
  | jsonfilter -e '@.assets[*].browser_download_url' 2>/dev/null \
  | grep -E 'mihomo-linux-arm64-v[0-9.]+\.gz$' | head -1)
if [ -n "$core_url" ] && curl -fsSL -o /tmp/clash_meta.gz "$core_url" \
   && gzip -dc /tmp/clash_meta.gz > /etc/openclash/core/clash_meta; then
  chmod +x /etc/openclash/core/clash_meta
  log "OK   openclash mihomo core ($core_url)"
else
  log "MISS openclash mihomo core (download from LuCI Version Update instead)"
fi

# --- Nikki (official feed, added manually: feed.sh refuses non-fw4 builds;
#     this rootfs is fw3/iptables-legacy for Android kernels, so Nikki's
#     nftables transparent proxy may not function on-device) ---
. /etc/openwrt_release
if wget -qO /tmp/nikki-key-build.pub https://nikkinikki.pages.dev/key-build.pub; then
  opkg-key add /tmp/nikki-key-build.pub >>/tmp/opkg-custom.log 2>&1 || true
  grep -q nikki /etc/opkg/customfeeds.conf 2>/dev/null || \
    echo "src/gz nikki https://nikkinikki.pages.dev/openwrt-24.10/$DISTRIB_ARCH/nikki" >> /etc/opkg/customfeeds.conf
  opkg update >>/tmp/opkg-custom.log 2>&1 || true
  try_install "nikki-deps" yq
  if opkg install nikki luci-app-nikki >>/tmp/opkg-custom.log 2>&1; then
    log "OK   nikki (nikki luci-app-nikki)"
  elif opkg install --force-depends nikki luci-app-nikki mihomo-meta >>/tmp/opkg-custom.log 2>&1; then
    log "OK   nikki (nikki luci-app-nikki mihomo-meta, --force-depends: firewall4/kmod-nft deps skipped for fw3 rootfs)"
  else
    log "MISS nikki (nikki luci-app-nikki)"
  fi
else
  log "MISS nikki (feed key download failed)"
fi

# --- Optional tools ala XIDZs-WRT ---
try_install "tailscale" tailscale
try_install "luci-app-tailscale" luci-app-tailscale
try_install "adguardhome" adguardhome
try_install "aria2" aria2 luci-app-aria2
try_install "samba4" samba4-server luci-app-samba4
try_install "filemanager" luci-app-filemanager
opkg list-installed | grep -q '^luci-app-filemanager ' || try_install "filebrowser (pengganti filemanager)" luci-app-filebrowser
try_install "eqosplus" luci-app-eqosplus
opkg list-installed | grep -q '^luci-app-eqosplus ' || try_install "eqos (pengganti eqosplus)" luci-app-eqos
try_install "internet-detector" luci-app-internet-detector
try_install "netmonitor" luci-app-netmonitor
try_install "ookla-speedtest" ookla-speedtest
opkg list-installed | grep -q '^ookla-speedtest ' || try_install "speedtest (pengganti ookla)" luci-app-speedtest
try_install "auto-time-sync (ntpc)" luci-app-ntpc
try_install "ip-information (luci-app-commands)" luci-app-commands
try_install "fix-ttl (luci-app-ttl)" luci-app-ttl

# Fix TTL fallback: fw3 include setting TTL=64 (guarded, no-op if xt_HL missing)
if ! opkg list-installed | grep -q '^luci-app-ttl '; then
  cat > /etc/firewall.ttl <<'TTLEOF'
iptables -t mangle -C POSTROUTING -j TTL --ttl-set 64 2>/dev/null || \
iptables -t mangle -A POSTROUTING -j TTL --ttl-set 64 2>/dev/null || true
TTLEOF
  uci -q get firewall.ttl >/dev/null || {
    uci set firewall.ttl=include
    uci set firewall.ttl.path='/etc/firewall.ttl'
    uci set firewall.ttl.reload='1'
    uci commit firewall
  }
  log "OK   fix-ttl (skrip fw3 /etc/firewall.ttl, pengganti paket luci-app-ttl)"
fi

# IP information helper
cat > /usr/bin/ipinfo <<'IPEOF'
#!/bin/sh
echo "WAN IP: $(curl -fsS --max-time 10 https://api.ipify.org 2>/dev/null || echo unknown)"
ip -brief addr 2>/dev/null || ip addr
IPEOF
chmod +x /usr/bin/ipinfo
log "OK   ipinfo (/usr/bin/ipinfo)"

# Enable services (best effort; first boot decides)
for svc in uhttpd adguardhome aria2 samba4 tailscale sysntpd; do
  /etc/init.d/$svc enable 2>/dev/null || true
done

cp /tmp/opkg-custom.log /etc/droidspaces-opkg.log 2>/dev/null || true
opkg list-installed > /etc/droidspaces-packages.txt
log "--- core check ---"
fail=0
for pkg in luci luci-theme-vantage luci-app-vantage luci-app-openclash nikki luci-app-nikki wireguard-tools; do
  if opkg list-installed | grep -q "^$pkg "; then
    log "CORE OK   $pkg"
  else
    log "CORE MISS $pkg"
    fail=1
  fi
done
cat "$REPORT"
exit $fail
