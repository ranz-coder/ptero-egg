#!/usr/bin/env bash
set -u

echo "=========================================="
echo "   INIT SYSTEM & HARDWARE DIAGNOSTICS"
echo "=========================================="
echo "Host / OS   : $(uname -srmo)"
echo "Hostname    : $(hostname)"
echo "CPU Model   : $(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2 | xargs || echo 'N/A')"
echo "CPU Cores   : $(nproc 2>/dev/null || echo 'N/A')"
echo "Memory (MB) : $(free -m 2>/dev/null | awk '/^Mem:/ {print $3 "M used / " $2 "M total (" $7 "M avail)"}' || echo 'N/A')"
echo "Disk (/mnt) : $(df -h /mnt/server 2>/dev/null | awk 'NR==2 {print $3 " / " $2 " (" $5 " used)"}' || echo 'N/A')"
echo "Server IP   : $(hostname -I 2>/dev/null | awk '{print $1}' || echo 'N/A')"

# Cek kesiapan dependensi / sistem
READY=1
for cmd in bash curl jq git; do
  if command -v "$cmd" >/dev/null 2>&1; then
    echo "[OK] Perintah '$cmd' tersedia"
  else
    echo "[WARN] Perintah '$cmd' tidak ditemukan"
  fi
done

# Cek koneksi jaringan keluar singkat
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

# Jalankan skrip aplikasi utama jika ada
if [[ -f "./app.sh" ]]; then
  bash ./app.sh
else
  echo "Menunggu skrip app.sh (mode standby)..."
  while true; do sleep 3600; done
fi
