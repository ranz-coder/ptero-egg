#!/usr/bin/env bash
set -u

echo "=========================================="
echo "   INIT SYSTEM & HARDWARE DIAGNOSTICS"
echo "=========================================="
echo "Host / OS   : $(uname -srmo 2>/dev/null || echo 'N/A')"
echo "Hostname    : $(hostname 2>/dev/null || echo 'N/A')"
echo "CPU Model   : $(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2 | xargs || echo 'N/A')"
echo "CPU Cores   : $(nproc 2>/dev/null || echo 'N/A')"

MEM_INFO=$(free -m 2>/dev/null | awk '/^Mem:/ {if ($2 != "") print $3 "M used / " $2 "M total (" $7 "M avail)"}')
if [[ -z "${MEM_INFO:-}" && -r /proc/meminfo ]]; then
  MEM_TOTAL_KB=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
  MEM_AVAIL_KB=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
  if [[ -n "${MEM_TOTAL_KB:-}" && "${MEM_TOTAL_KB}" -gt 0 ]]; then
    MEM_TOTAL_MB=$((MEM_TOTAL_KB / 1024))
    MEM_AVAIL_MB=$((${MEM_AVAIL_KB:-0} / 1024))
    MEM_USED_MB=$((MEM_TOTAL_MB - MEM_AVAIL_MB))
    MEM_INFO="${MEM_USED_MB}M used / ${MEM_TOTAL_MB}M total (${MEM_AVAIL_MB}M avail)"
  fi
fi
echo "Memory (MB) : ${MEM_INFO:-N/A}"

DISK_TARGET="/home/container"
[[ -d "$DISK_TARGET" ]] || DISK_TARGET="."
DISK_INFO=$(df -h "$DISK_TARGET" 2>/dev/null | awk 'NR==2 {print $3 " / " $2 " (" $5 " used)"}')
echo "Disk ($DISK_TARGET) : ${DISK_INFO:-N/A}"

SERVER_IP=$(hostname -I 2>/dev/null | awk '{print $1}')
echo "Server IP   : ${SERVER_IP:-N/A}"

READY=1
for cmd in bash curl git; do
  if command -v "$cmd" >/dev/null 2>&1; then
    echo "[OK] Perintah '$cmd' tersedia"
  else
    echo "[WARN] Perintah '$cmd' tidak ditemukan"
  fi
done

if curl -fsI --max-time 5 https://api.github.com >/dev/null 2>&1; then
  echo "[OK] Koneksi internet / GitHub siap"
else
  echo "[WARN] Koneksi ke GitHub gagal atau lambat"
  READY=0
fi

if [[ "$READY" -eq 1 ]]; then
  echo "STATUS      : SYSTEM READY"
else
  echo "STATUS      : SYSTEM READY WITH WARNINGS"
fi
echo "=========================================="

if [[ -f "./app.sh" ]]; then
  echo "Menjalankan ./app.sh..."
  exec bash ./app.sh
else
  echo "Menunggu skrip app.sh (mode standby)..."
  while true; do
    sleep 3600
  done
fi
