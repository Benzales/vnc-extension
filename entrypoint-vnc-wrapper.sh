#!/bin/bash
set -e

# VNC Wrapper Entrypoint
# This script starts VNC server, then chains to the original container's entrypoint/command

echo "[VNC Wrapper] Starting entrypoint..."

# Start VNC server if enabled
if [ "${VNC_ENABLED:-1}" = "1" ]; then
    echo "[VNC Wrapper] Starting VNC server..."
    
    # Start D-Bus (required for XFCE4)
    if [ -x /usr/bin/dbus-daemon ]; then
        mkdir -p /run/dbus
        dbus-daemon --system --fork 2>/dev/null || true
    fi
    
    # Start VNC server on configurable display (default :3 to avoid conflicts)
    VNC_DISPLAY="${VNC_DISPLAY:-:3}"
    VNC_PORT=$((5900 + ${VNC_DISPLAY#:}))
    export DISPLAY="$VNC_DISPLAY"
    
    # Start Xvnc directly (vncserver wrapper has issues in containers)
    Xvnc "$VNC_DISPLAY" \
        -geometry 1920x1080 \
        -depth 24 \
        -rfbport "$VNC_PORT" \
        -SecurityTypes VncAuth \
        -rfbauth /root/.vnc/passwd \
        -desktop "Cobot AMD64" \
        -localhost no \
        >> /var/log/vnc.log 2>&1 &
    
    VNC_PID=$!
    
    # Wait for VNC to be ready
    sleep 3
    
    # Start XFCE4 on the VNC display
    DISPLAY="$VNC_DISPLAY" startxfce4 >> /var/log/xfce4.log 2>&1 &
    
    echo "[VNC Wrapper] VNC server started on display $VNC_DISPLAY (port $VNC_PORT)"
else
    echo "[VNC Wrapper] VNC disabled (VNC_ENABLED=${VNC_ENABLED})"
fi

# Chain to original entrypoint/command
# If arguments were passed, execute them
# Otherwise, keep container running
if [ $# -gt 0 ]; then
    echo "[VNC Wrapper] Executing command: $@"
    exec "$@"
else
    echo "[VNC Wrapper] No command specified, keeping container alive"
    # Keep container running by tailing VNC log
    if [ "${VNC_ENABLED:-1}" = "1" ]; then
        tail -f /var/log/vnc.log /root/.vnc/*.log 2>/dev/null || tail -f /dev/null
    else
        # If VNC is disabled, just keep container alive
        tail -f /dev/null
    fi
fi

