#!/usr/bin/env bash
set -euo pipefail

PID_DIR="/tmp"
XVFB_PID_FILE="${PID_DIR}/virdevenv-xvfb.pid"
VNC_PID_FILE="${PID_DIR}/virdevenv-x11vnc.pid"
APP_PID_FILE="${PID_DIR}/virdevenv-koreader.pid"

kill_recorded_pid() {
    local pid_file="$1"

    if [[ ! -f "$pid_file" ]]; then
        return 0
    fi

    local pid
    pid="$(cat "$pid_file")"
    if [[ -z "$pid" ]]; then
        rm -f "$pid_file"
        return 0
    fi

    if kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null || true
        for _ in $(seq 1 50); do
            if ! kill -0 "$pid" 2>/dev/null; then
                break
            fi
        done
        if kill -0 "$pid" 2>/dev/null; then
            kill -KILL "$pid" 2>/dev/null || true
        fi
    fi

    rm -f "$pid_file"
}

kill_recorded_pid "$APP_PID_FILE"
kill_recorded_pid "$VNC_PID_FILE"
kill_recorded_pid "$XVFB_PID_FILE"

echo "virdevenv stopped."