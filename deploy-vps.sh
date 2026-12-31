#!/usr/bin/env bash
# AntiMaceo / AntiGem Server-mode deployment helper for Debian (VPS).
# Defaults:
#   - SSH configured on port 2222
#   - bridge installed at ~/.antigem/agy_ide_bridge for the target user
#   - OpenCode CLI installed at ~/.opencode/bin/opencode (v1.19.6, x64/aarch64)
#   - OpenCode Unlimited gateway is embedded in the bridge; it starts on 127.0.0.1:18080
# Everything is optional/selectable; the phone's local OpenCode Unlimited is not touched.
set -Eeuo pipefail

REPO="${REPO:-TuleMC/AntiGem-Unlimited}"
RELEASE_TAG="${RELEASE_TAG:-v3.0.0-beta.13}"
SSH_PORT="${SSH_PORT:-2222}"
BRIDGE_PORT="${BRIDGE_PORT:-1234}"
HUB_PORT="${HUB_PORT:-1235}"
OPENCODE_VERSION="${OPENCODE_VERSION:-v1.19.6}"
TARGET_USER="${TARGET_USER:-}"
TARGET_HOME_OVERRIDE=""
BRIDGE_FILE="${BRIDGE_FILE:-}"
BRIDGE_URL="${BRIDGE_URL:-}"
OPENCODE_URL="${OPENCODE_URL:-}"
DO_PACKAGES=1
DO_SSH=1
DO_BRIDGE=1
DO_OPENCODE=1
DO_AGY=0
DO_CLAUDE=0
DO_SMOKE=0
FORCE=0

log() { printf '\033[1;31m[antimaceo]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[antimaceo] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Usage: deploy-vps.sh [options]

Options:
  --user NAME          SSH/login user that will own the bridge (default: SUDO_USER, or antimaceo if root)
  --home DIR           override the target user's home directory (testing/custom installs)
  --ssh-port N         SSH port to configure and use in the app (default: 2222)
  --bridge-port N      bridge port (default: 1234)
  --hub-port N         hub port (default: 1235)
  --opencode-version V OpenCode version to install (default: v1.19.6)
  --bridge-file PATH   use a local agy_ide_bridge binary instead of downloading it
  --bridge-url URL     override bridge download URL
  --opencode-url URL   override OpenCode archive download URL
  --skip-packages      do not apt-get install missing packages
  --skip-ssh           do not change sshd/port 2222/firewall
  --skip-bridge        do not install the bridge
  --skip-opencode      do not install OpenCode CLI
  --with-agy           also run Antigravity's official installer as the target user
  --with-claude        also run Claude Code's official installer as the target user
  --smoke-test         start the bridge briefly on test ports and check the local gateway /healthz
  --force              overwrite existing bridge/OpenCode binaries
  -h, --help           show this help

Recommended: run as your normal VPS user with sudo, or as root with --user NAME.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --user) TARGET_USER="${2:?missing value}"; shift 2 ;;
    --home) TARGET_HOME_OVERRIDE="${2:?missing value}"; shift 2 ;;
    --ssh-port) SSH_PORT="${2:?missing value}"; shift 2 ;;
    --bridge-port) BRIDGE_PORT="${2:?missing value}"; shift 2 ;;
    --hub-port) HUB_PORT="${2:?missing value}"; shift 2 ;;
    --opencode-version) OPENCODE_VERSION="${2:?missing value}"; shift 2 ;;
    --bridge-file) BRIDGE_FILE="${2:?missing value}"; shift 2 ;;
    --bridge-url) BRIDGE_URL="${2:?missing value}"; shift 2 ;;
    --opencode-url) OPENCODE_URL="${2:?missing value}"; shift 2 ;;
    --skip-packages) DO_PACKAGES=0; shift ;;
    --skip-ssh) DO_SSH=0; shift ;;
    --skip-bridge) DO_BRIDGE=0; shift ;;
    --skip-opencode) DO_OPENCODE=0; shift ;;
    --with-agy) DO_AGY=1; shift ;;
    --with-claude) DO_CLAUDE=1; shift ;;
    --smoke-test) DO_SMOKE=1; shift ;;
    --force) FORCE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1 (use --help)" ;;
  esac
done

[[ "$SSH_PORT" =~ ^[0-9]+$ ]] && (( SSH_PORT >= 1 && SSH_PORT <= 65535 )) || die "invalid --ssh-port"
[[ "$BRIDGE_PORT" =~ ^[0-9]+$ ]] && [[ "$HUB_PORT" =~ ^[0-9]+$ ]] || die "invalid bridge/hub port"
[[ "$BRIDGE_PORT" != "$HUB_PORT" ]] || die "bridge and hub ports must differ"

if [[ -z "$TARGET_USER" ]]; then
  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER:-}" != "root" ]]; then
    TARGET_USER="$SUDO_USER"
  elif [[ "${EUID}" -ne 0 ]]; then
    TARGET_USER="$(id -un)"
  else
    TARGET_USER="antimaceo"
  fi
fi

if [[ "${EUID}" -eq 0 ]]; then
  SUDO=""
elif command -v sudo >/dev/null 2>&1; then
  SUDO="sudo"
else
  die "need root or sudo to install packages/configure SSH; or use --skip-packages --skip-ssh"
fi

as_root() { if [[ -n "$SUDO" ]]; then $SUDO "$@"; else "$@"; fi; }

if ! id "$TARGET_USER" >/dev/null 2>&1; then
  [[ -n "$SUDO" || "${EUID}" -eq 0 ]] || die "user $TARGET_USER does not exist"
  log "creating user $TARGET_USER"
  as_root useradd -m -s /bin/bash "$TARGET_USER"
  if [[ -f /root/.ssh/authorized_keys ]]; then
    as_root install -d -m 700 -o "$TARGET_USER" -g "$TARGET_USER" "/home/$TARGET_USER/.ssh"
    as_root install -m 600 -o "$TARGET_USER" -g "$TARGET_USER" /root/.ssh/authorized_keys "/home/$TARGET_USER/.ssh/authorized_keys"
    log "copied /root/.ssh/authorized_keys to $TARGET_USER"
  fi
fi

TARGET_HOME="${TARGET_HOME_OVERRIDE:-$(getent passwd "$TARGET_USER" | cut -d: -f6)}"
[[ -n "$TARGET_HOME" ]] || die "cannot resolve home of $TARGET_USER"
TARGET_GROUP="$(id -gn "$TARGET_USER")"
[[ -d "$TARGET_HOME" ]] || as_root mkdir -p "$TARGET_HOME"

run_as_user() {
  local cmd="$1"
  if [[ "$(id -un)" == "$TARGET_USER" && -z "$TARGET_HOME_OVERRIDE" ]]; then
    bash -lc "$cmd"
  elif [[ "${EUID}" -eq 0 ]]; then
    runuser -u "$TARGET_USER" -- bash -lc "$cmd"
  else
    sudo -u "$TARGET_USER" bash -lc "$cmd"
  fi
}

arch_raw="$(uname -m)"
case "$arch_raw" in
  x86_64|amd64) ARCH="amd64"; OC_ARCH="x64" ;;
  aarch64|arm64) ARCH="arm64"; OC_ARCH="arm64" ;;
  *) die "unsupported CPU architecture: $arch_raw (need x86_64 or aarch64)" ;;
esac

if [[ "$DO_PACKAGES" -eq 1 ]]; then
  need=()
  for c in tmux git curl tar xz; do command -v "$c" >/dev/null 2>&1 || need+=("$c"); done
  if command -v dpkg >/dev/null 2>&1; then
    dpkg -s openssh-server >/dev/null 2>&1 || need+=(openssh-server)
  else
    command -v sshd >/dev/null 2>&1 || need+=(openssh-server)
  fi
  if [[ ${#need[@]} -gt 0 ]]; then
    log "installing packages: ${need[*]}"
    as_root apt-get update -y
    as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${need[@]}"
  else
    log "required packages already installed"
  fi
fi

if [[ "$DO_SSH" -eq 1 ]]; then
  command -v sshd >/dev/null 2>&1 || [[ -x /usr/sbin/sshd ]] || die "sshd not installed (run without --skip-packages)"
  SSH_CFG_DIR="/etc/ssh/sshd_config.d"
  DROPIN="$SSH_CFG_DIR/10-antimaceo.conf"
  as_root mkdir -p "$SSH_CFG_DIR"
  if ! grep -qE '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config\.d/\*\.conf' /etc/ssh/sshd_config 2>/dev/null; then
    log "adding Include /etc/ssh/sshd_config.d/*.conf to sshd_config"
    as_root cp -a /etc/ssh/sshd_config "/etc/ssh/sshd_config.antimaceo.bak.$(date +%s)"
    printf '\n# Added by AntiMaceo deploy script\nInclude /etc/ssh/sshd_config.d/*.conf\n' | as_root tee -a /etc/ssh/sshd_config >/dev/null
  fi
  {
    printf '# Added by AntiMaceo deploy script (app connects on this port)\n'
    if [[ "$SSH_PORT" != "22" ]]; then printf 'Port 22\n'; fi
    printf 'Port %s\n' "$SSH_PORT"
  } > "$DROPIN"
  if ! as_root sshd -t; then
    rm -f "$DROPIN"
    die "sshd configuration test failed; drop-in removed, nothing changed"
  fi
  as_root chmod 644 "$DROPIN"
  if command -v ufw >/dev/null 2>&1 && as_root ufw status 2>/dev/null | grep -q 'Status: active'; then
    as_root ufw allow "${SSH_PORT}/tcp" || true
  fi
  if command -v firewall-cmd >/dev/null 2>&1 && as_root firewall-cmd --state >/dev/null 2>&1; then
    as_root firewall-cmd --permanent --add-port="${SSH_PORT}/tcp" || true
    as_root firewall-cmd --reload || true
  fi
  if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
    as_root systemctl enable ssh >/dev/null 2>&1 || true
    as_root systemctl restart ssh
  elif command -v service >/dev/null 2>&1; then
    as_root service ssh restart || as_root service sshd restart || true
  fi
  log "sshd configured with Port $SSH_PORT (test it from a NEW connection before closing this one: ssh -p $SSH_PORT $TARGET_USER@<server>)"
fi

if [[ "$DO_BRIDGE" -eq 1 ]]; then
  BRIDGE_DIR="$TARGET_HOME/.antigem"
  BRIDGE_BIN="$BRIDGE_DIR/agy_ide_bridge"
  as_root install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$BRIDGE_DIR"
  if [[ -x "$BRIDGE_BIN" && "$FORCE" -eq 0 ]]; then
    log "bridge already present at $BRIDGE_BIN (use --force to replace)"
  else
    tmp="$(mktemp -d)"
    trap 'rm -rf "${tmp:-}"' EXIT
    if [[ -n "$BRIDGE_FILE" ]]; then
      [[ -f "$BRIDGE_FILE" ]] || die "bridge file not found: $BRIDGE_FILE"
      cp "$BRIDGE_FILE" "$tmp/agy_ide_bridge"
    else
      url="${BRIDGE_URL:-https://github.com/$REPO/releases/download/$RELEASE_TAG/agy_ide_bridge_linux_$ARCH}"
      log "downloading bridge: $url"
      curl -fL --retry 3 --connect-timeout 20 "$url" -o "$tmp/agy_ide_bridge"
    fi
    as_root install -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$tmp/agy_ide_bridge" "$BRIDGE_BIN"
    rm -rf "$tmp"; trap - EXIT
  fi
  run_as_user "\"$BRIDGE_BIN\" --help >/dev/null" || die "bridge binary does not run on this server"
  log "bridge installed at $BRIDGE_BIN (version matches AntiMaceo 3.0.0-beta.13)"
fi

if [[ "$DO_OPENCODE" -eq 1 ]]; then
  OC_DIR="$TARGET_HOME/.opencode/bin"
  OC_BIN="$OC_DIR/opencode"
  have_ver=""
  if [[ -x "$OC_BIN" ]]; then have_ver="$(run_as_user "\"$OC_BIN\" --version 2>/dev/null" | tail -n1 | awk '{print $NF}')" || true; fi
  want_ver="${OPENCODE_VERSION#v}"
  if [[ -n "$have_ver" && "$have_ver" == "$want_ver" && "$FORCE" -eq 0 ]]; then
    log "OpenCode $have_ver already installed at $OC_BIN"
  else
    tmp="$(mktemp -d)"
    trap 'rm -rf "${tmp:-}"' EXIT
    url="${OPENCODE_URL:-https://github.com/anomalyco/opencode/releases/download/$OPENCODE_VERSION/opencode-linux-$OC_ARCH.tar.gz}"
    log "downloading OpenCode $OPENCODE_VERSION ($OC_ARCH): $url"
    curl -fL --retry 3 --connect-timeout 20 "$url" -o "$tmp/opencode.tar.gz"
    tar -xzf "$tmp/opencode.tar.gz" -C "$tmp"
    [[ -f "$tmp/opencode" ]] || die "opencode binary not found in archive"
    as_root install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$OC_DIR"
    as_root install -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$tmp/opencode" "$OC_BIN"
    rm -rf "$tmp"; trap - EXIT
  fi
  ver="$(run_as_user "\"$OC_BIN\" --version 2>/dev/null" | tail -n1)" || true
  log "OpenCode ready at $OC_BIN${ver:+ ($ver)}"
fi

if [[ "$DO_AGY" -eq 1 ]]; then
  log "installing Antigravity (agy) as $TARGET_USER"
  run_as_user "curl -fsSL https://antigravity.google/cli/install.sh | bash" || log "agy installer failed (optional; install later from the app)"
fi
if [[ "$DO_CLAUDE" -eq 1 ]]; then
  log "installing Claude Code as $TARGET_USER"
  run_as_user "curl -fsSL https://claude.ai/install.sh | bash" || log "claude installer failed (optional; install later from the app)"
fi

if [[ "$DO_SMOKE" -eq 1 ]]; then
  [[ "$DO_BRIDGE" -eq 1 || -x "$TARGET_HOME/.antigem/agy_ide_bridge" ]] || die "smoke test needs the bridge installed"
  log "smoke test: starting bridge briefly with gateway included"
  test_token="$(head -c 64 /dev/urandom | tr -dc 'A-Za-z0-9' | head -c 12)"
  test_log="$TARGET_HOME/.antigem/deploy-smoke.log"
  run_as_user "nohup \"$TARGET_HOME/.antigem/agy_ide_bridge\" -f --token '$test_token' -p 11234 --hub-port 11235 --bind 127.0.0.1 --no-hub --no-claude > '$test_log' 2>&1 & echo \$! > '$TARGET_HOME/.antigem/deploy-smoke.pid'"
  ok=0
  for _ in $(seq 1 45); do
    if curl -fsS --max-time 2 http://127.0.0.1:18080/healthz >/tmp/antimaceo-health.json 2>/dev/null; then ok=1; break; fi
    sleep 1
  done
  pid="$(cat "$TARGET_HOME/.antigem/deploy-smoke.pid" 2>/dev/null || true)"
  if [[ -n "$pid" ]]; then as_root kill "$pid" >/dev/null 2>&1 || true; fi
  if [[ "$ok" -eq 1 ]]; then
    log "smoke test OK: gateway $(head -c 160 /tmp/antimaceo-health.json 2>/dev/null)"
  else
    log "smoke test FAILED; last log lines:"
    tail -n 15 "$test_log" 2>/dev/null || true
    exit 1
  fi
fi

log "done."
cat <<EOF

AntiMaceo app -> Settings > Servers:
  Where the server runs: SSH tunnel
  SSH host: <your VPS IP/name>
  SSH port: $SSH_PORT
  SSH user: $TARGET_USER
  SSH auth: private key (or password if PasswordAuthentication is enabled)
  Bridge address: http://127.0.0.1:$BRIDGE_PORT
  Hub address:    http://127.0.0.1:$HUB_PORT
  Advanced: bridge binary ~/.antigem/agy_ide_bridge
            OpenCode binary ~/.opencode/bin/opencode
            bridge folder .antigem
Then Save Server & Security Settings -> Reopen -> Start in Server control.

OpenCode Unlimited on the VPS: the bridge starts its embedded gateway automatically on
127.0.0.1:18080 and registers provider "unlimited" in OpenCode; the local gateway on
your phone (and all local-mode behavior) remains unchanged.

Make sure your VPS provider firewall allows TCP $SSH_PORT. Keep port 22 open until you
verify a new SSH connection on port $SSH_PORT works.
EOF
