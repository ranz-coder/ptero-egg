#!/usr/bin/env bash
set -u

NODE_DIR="/home/container/node"
BUN_DIR="/usr/local/bun"
GO_DIR="/usr/local/go"
export PLAYWRIGHT_BROWSERS_PATH="/usr/local/share/playwright"

mkdir -p "$NODE_DIR" /home/container/run /home/container/logs
export PATH="$NODE_DIR/bin:$BUN_DIR/bin:$GO_DIR/bin:$PATH"

{
  echo "export PATH=\"$NODE_DIR/bin:$BUN_DIR/bin:$GO_DIR/bin:\$PATH\""
  echo "export NODE_PATH=\"$NODE_DIR/lib/node_modules\""
  echo "export PLAYWRIGHT_BROWSERS_PATH=\"$PLAYWRIGHT_BROWSERS_PATH\""
} > /home/container/.bashrc

PHP_FPM_PID=""
NGINX_PID=""
CF_PID=""
LOOP_PID=""

# --- Bersihkan proses background dan keluar cepat saat server di-stop ---
cleanup_procs() {
    trap - SIGTERM SIGINT
    echo ""
    echo "[MCHOST BASH] Sinyal stop diterima, menghentikan layanan..."
    [ -n "${CF_PID:-}" ] && kill -TERM "$CF_PID" 2>/dev/null || true
    [ -n "${NGINX_PID:-}" ] && kill -TERM "$NGINX_PID" 2>/dev/null || true
    [ -n "${PHP_FPM_PID:-}" ] && kill -TERM "$PHP_FPM_PID" 2>/dev/null || true
    [ -n "${LOOP_PID:-}" ] && kill -TERM "$LOOP_PID" 2>/dev/null || true
    pkill -TERM -f "cloudflared tunnel run" 2>/dev/null || true
    wait 2>/dev/null || true
    echo "[MCHOST BASH] Server berhenti."
    exit 0
}
trap cleanup_procs SIGTERM SIGINT

# --- Manajemen versi Node.js ---
if [ -n "${NODE_VERSION:-}" ]; then
    [ -x "$NODE_DIR/bin/node" ] && CURRENT_VER=$("$NODE_DIR/bin/node" -v) || CURRENT_VER="none"
    if command -v jq >/dev/null 2>&1; then
        TARGET_VER=$(curl -fsSL --max-time 10 https://nodejs.org/dist/index.json 2>/dev/null | jq -r "map(select(.version)) | .[] | select(.version | startswith(\"v${NODE_VERSION}\")) | .version" | head -n 1)
    else
        TARGET_VER=""
    fi

    if [ -z "$TARGET_VER" ] || [ "$TARGET_VER" == "null" ]; then
        if [[ "${NODE_VERSION}" == v* ]]; then
            TARGET_VER="${NODE_VERSION}"
        else
            TARGET_VER="v${NODE_VERSION}.0.0"
        fi
    fi

    if [[ "$CURRENT_VER" != "$TARGET_VER" ]]; then
        rm -rf "${NODE_DIR:?}/"* && cd /tmp || exit 1
        curl -fL --max-time 120 "https://nodejs.org/dist/${TARGET_VER}/node-${TARGET_VER}-linux-x64.tar.gz" -o node.tar.gz
        tar -xf node.tar.gz --strip-components=1 -C "$NODE_DIR" && rm -f node.tar.gz
        "$NODE_DIR/bin/npm" install -g npm@latest pm2 pnpm yarn playwright --loglevel=error
        cd /home/container || exit 1
    fi
fi

# --- Nginx + PHP-FPM ---
PORT="${SERVER_PORT:-8080}"

if [ -f /etc/nginx/nginx.conf.template ] && [ -f /etc/php/8.3/fpm/php-fpm.conf ] && command -v php-fpm8.3 >/dev/null 2>&1 && command -v nginx >/dev/null 2>&1; then
    sed "s/\${SERVER_PORT_PLACEHOLDER}/${PORT}/" /etc/nginx/nginx.conf.template > /home/container/run/nginx.conf

    php-fpm8.3 -y /etc/php/8.3/fpm/php-fpm.conf --nodaemonize \
        > /home/container/logs/php-fpm.log 2>&1 &
    PHP_FPM_PID=$!

    sleep 0.5

    nginx -c /home/container/run/nginx.conf -g "daemon off;" \
        > /home/container/logs/nginx.log 2>&1 &
    NGINX_PID=$!

    echo -e "\033[1;32mPHP web server aktif di port ${PORT}\033[0m (nginx + php-fpm)"
fi

# --- Opsional Cloudflare Tunnel ---
if [[ "${ENABLE_CF_TUNNEL:-}" == "true" ]] || [[ "${ENABLE_CF_TUNNEL:-}" == "1" ]]; then
    if [ -n "${CF_TOKEN:-}" ] && command -v cloudflared >/dev/null 2>&1; then
        pkill -f cloudflared 2>/dev/null || true
        cloudflared tunnel run --token "${CF_TOKEN}" > /home/container/.cloudflared.log 2>&1 &
        CF_PID=$!
    fi
fi

# --- Warna ANSI ---
RESET='\033[0m'
BOLD='\033[1m'
CYAN='\033[1;36m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
BLUE='\033[1;34m'
MAGENTA='\033[1;35m'
PINK='\033[38;5;212m'
GRAY='\033[0;90m'

LINE="${GRAY}$(printf '%.0s─' $(seq 1 60))${RESET}"

# --- Helper: progress bar ---
make_bar() {
    local percent=${1:-0}
    [ "$percent" -lt 0 ] 2>/dev/null && percent=0
    [ "$percent" -gt 100 ] 2>/dev/null && percent=100
    local width=25
    local filled=$(( percent * width / 100 ))
    [ "$filled" -gt "$width" ] && filled=$width
    local empty=$(( width - filled ))
    local bar=""
    [ "$filled" -gt 0 ] && bar+=$(printf '%0.s█' $(seq 1 $filled))
    [ "$empty" -gt 0 ] && bar+=$(printf '%0.s░' $(seq 1 $empty))
    echo -n "$bar"
}

# --- Ambil data sistem dengan aman ---
MEM_USED=$(free -m 2>/dev/null | awk '/Mem:/ {print $3}')
MEM_TOTAL=$(free -m 2>/dev/null | awk '/Mem:/ {print $2}')
if [ -n "${MEM_TOTAL:-}" ] && [ "${MEM_TOTAL}" -gt 0 ]; then
    MEM_PERCENT=$(( ${MEM_USED:-0} * 100 / MEM_TOTAL ))
else
    MEM_USED=0
    MEM_TOTAL=0
    MEM_PERCENT=0
fi

DISK_TARGET="/home/container"
[ -d "$DISK_TARGET" ] || DISK_TARGET="/"
DISK_USED=$(df -h "$DISK_TARGET" 2>/dev/null | awk 'NR==2 {print $3}')
DISK_TOTAL=$(df -h "$DISK_TARGET" 2>/dev/null | awk 'NR==2 {print $2}')
DISK_PERCENT=$(df -h "$DISK_TARGET" 2>/dev/null | awk 'NR==2 {print $5}' | tr -d '%')
DISK_PERCENT=${DISK_PERCENT:-0}

OS_NAME=$(grep -oP '(?<=^PRETTY_NAME=).' /etc/os-release 2>/dev/null | tr -d '"' || uname -srmo)
CPU_MODEL=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2 | sed 's/^ //' || echo 'N/A')
CPU_CORES=$(nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo 2>/dev/null || echo '1')
UPTIME_STR=$(uptime -p 2>/dev/null | sed 's/up //' || echo 'N/A')
LOC_STR=$(curl -fsSL --max-time 4 ipinfo.io/country 2>/dev/null || echo 'Unknown')

echo -e "${GREEN}${BOLD}"
figlet -f standard MCHOST BASH 2>/dev/null || echo "MCHOST BASH"
echo -e "${RESET}"
echo -e "$LINE"
echo -e "${CYAN}Location${RESET}   : ${LOC_STR}"
echo -e "${CYAN}OS${RESET}         : ${OS_NAME}"
echo -e "${CYAN}CPU${RESET}        : ${CPU_MODEL} (${CPU_CORES} Cores)"
echo -e "${CYAN}Uptime${RESET}     : ${UPTIME_STR}"
echo -e "${CYAN}RAM${RESET}  ${YELLOW}${MEM_PERCENT}%${RESET}  ${GREEN}$(make_bar "$MEM_PERCENT")${RESET}  ${GRAY}${MEM_USED}/${MEM_TOTAL}MB${RESET}"
echo -e "${CYAN}Disk${RESET} ${YELLOW}${DISK_PERCENT}%${RESET}  ${YELLOW}$(make_bar "$DISK_PERCENT")${RESET}  ${GRAY}${DISK_USED:-N/A}/${DISK_TOTAL:-N/A}${RESET}"
echo -e "$LINE"
echo -e "${BLUE}Node.js${RESET}      : $(node -v 2>/dev/null || echo -e "${GRAY}Not Installed${RESET}")"
echo -e "${BLUE}Bun${RESET}          : $(command -v bun >/dev/null 2>&1 && echo "v$(bun -v 2>/dev/null)" || echo -e "${GRAY}Not Installed${RESET}")"
echo -e "${BLUE}Golang${RESET}       : $(command -v go >/dev/null 2>&1 && echo "v$(go version 2>/dev/null | awk '{print $3}' | sed 's/go//')" || echo -e "${GRAY}Not Installed${RESET}")"
echo -e "${BLUE}Python${RESET}       : $(command -v python3 >/dev/null 2>&1 && echo "v$(python3 --version 2>/dev/null | awk '{print $2}')" || echo -e "${GRAY}Not Installed${RESET}")"
echo -e "${BLUE}Playwright${RESET}   : $(command -v playwright >/dev/null 2>&1 && playwright --version 2>/dev/null | head -n 1 || echo -e "${GRAY}Not Installed${RESET}")"
echo -e "${BLUE}PHP${RESET}          : $(command -v php >/dev/null 2>&1 && php -v 2>/dev/null | head -n1 | awk '{print $2}' || echo -e "${GRAY}Not Installed${RESET}")"
if pgrep -f php-fpm8.3 > /dev/null 2>&1; then
    echo -e "${BLUE}PHP-FPM${RESET}      : ${GREEN}running${RESET} (socket: /home/container/run/php-fpm.sock)"
fi
if pgrep -x nginx > /dev/null 2>&1; then
    echo -e "${BLUE}Nginx${RESET}        : ${GREEN}running${RESET} (port: ${PORT})"
fi
echo -e "${BLUE}Java${RESET}         : $(command -v java >/dev/null 2>&1 && java -version 2>&1 | head -n1 | awk -F'"' '{print $2}' || echo -e "${GRAY}Not Installed${RESET}")"
echo -e "$LINE"
echo -e "${MAGENTA}MySQL Client${RESET} : $(command -v mysql >/dev/null 2>&1 && mysql --version 2>/dev/null | awk '{print $5}' | tr -d ',' || echo -e "${GRAY}Not Installed${RESET}")"
echo -e "$LINE"
echo -e "${PINK}${BOLD}MCHOST BASH siap. Silahkan masukan perintah.${RESET}"
echo "SYSTEM READY"

if [ "$#" -gt 0 ]; then
    exec "$@"
else
    while true; do
        sleep 10 &
        LOOP_PID=$!
        wait "$LOOP_PID" 2>/dev/null || true
    done
fi
