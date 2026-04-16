#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
KO_HOME_DIR="${HOME}/.config/koreader"
KO_DIR="${HOME}/koreader"
APPIMAGE="${KO_DIR}/koreader-v2026.03-x86_64.AppImage"
APP_ROOT="${KO_DIR}/squashfs-root"
DISPLAY_NUM=":87"
DISPLAY_INDEX="${DISPLAY_NUM#:}"
VNC_PORT="5987"
VNC_PASSWORD="virdevenv"
PID_DIR="/tmp"
XVFB_PID_FILE="${PID_DIR}/virdevenv-xvfb.pid"
VNC_PID_FILE="${PID_DIR}/virdevenv-x11vnc.pid"
APP_PID_FILE="${PID_DIR}/virdevenv-koreader.pid"
XVFB_LOG="${PID_DIR}/virdevenv-xvfb.log"
VNC_LOG="${PID_DIR}/virdevenv-x11vnc.log"
APP_LOG="${PID_DIR}/virdevenv-koreader.log"
XSOCK="/tmp/.X11-unix/X${DISPLAY_INDEX}"

# KOReader version: v2026.03 (exact AppImage match)
# Display: :87
# VNC port: 5987
# Auth mode: password
# VNC password: virdevenv

cleanup_on_error() {
    "$SCRIPT_DIR/virdevenv-stop.sh" >/dev/null 2>&1 || true
}

trap cleanup_on_error ERR

if [[ ! -x "$APPIMAGE" ]]; then
    echo "Missing KOReader AppImage: $APPIMAGE" >&2
    exit 1
fi

if [[ ! -x "$APP_ROOT/AppRun" ]]; then
    echo "Missing extracted KOReader AppRun: $APP_ROOT/AppRun" >&2
    exit 1
fi

mkdir -p "$KO_HOME_DIR/plugins"
ln -sfn "$REPO_ROOT" "$KO_HOME_DIR/plugins/suwayomi.koplugin"

rm -f "$XVFB_PID_FILE" "$VNC_PID_FILE" "$APP_PID_FILE"

Xvfb "$DISPLAY_NUM" -screen 0 1024x768x24 -nolisten tcp >"$XVFB_LOG" 2>&1 &
echo $! >"$XVFB_PID_FILE"

for _ in $(seq 1 200); do
    [[ -S "$XSOCK" ]] && break
    sleep 0.05
done

if [[ ! -S "$XSOCK" ]]; then
    echo "Xvfb did not create $XSOCK" >&2
    exit 1
fi

XVFB_PID="$(cat "$XVFB_PID_FILE")"
if ! kill -0 "$XVFB_PID" 2>/dev/null; then
    echo "Xvfb on $DISPLAY_NUM did not start; display may be in use by another process." >&2
    exit 1
fi

x11vnc -display "$DISPLAY_NUM" -rfbport "$VNC_PORT" -passwd "$VNC_PASSWORD" -forever -shared -noxdamage >"$VNC_LOG" 2>&1 &
echo $! >"$VNC_PID_FILE"

cd "$APP_ROOT"
DISPLAY="$DISPLAY_NUM" ./AppRun >"$APP_LOG" 2>&1 &
echo $! >"$APP_PID_FILE"

echo "virdevenv started on ${DISPLAY_NUM} with VNC port ${VNC_PORT}."
echo "Logs: $XVFB_LOG, $VNC_LOG, $APP_LOG"