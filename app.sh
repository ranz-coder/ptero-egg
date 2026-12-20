#!/usr/bin/env bash
set -u

LOOP_PID=""

cleanup() {
    trap - SIGTERM SIGINT
    echo ""
    echo "[app.sh] Menghentikan aplikasi dengan bersih..."
    [ -n "${LOOP_PID:-}" ] && kill -TERM "$LOOP_PID" 2>/dev/null || true
    wait 2>/dev/null || true
    exit 0
}
trap cleanup SIGTERM SIGINT

echo "[app.sh] Aplikasi berjalan..."

while true; do
    sleep 30 &
    LOOP_PID=$!
    wait "$LOOP_PID" 2>/dev/null || true
done
