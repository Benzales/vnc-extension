#!/bin/bash

# Custom VNC runner for cobot containers
# Integrates cobot's mount/port config with VNC capabilities

set -e

# Get cobot workspace root
COBOT_ROOT="/home/benz/cobot_ws"

# Default values
IMAGE_NAME=""
CONTAINER_NAME="cobot-amd64-vnc"
VNC_PORT="5910"
VNC_ENABLED="1"

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --image)
            IMAGE_NAME="$2"
            shift 2
            ;;
        --name)
            CONTAINER_NAME="$2"
            shift 2
            ;;
        --port)
            VNC_PORT="$2"
            shift 2
            ;;
        --disable-vnc)
            VNC_ENABLED="0"
            shift
            ;;
        -h|--help)
            echo "Usage: $0 --image <vnc-image> [options]"
            echo ""
            echo "Options:"
            echo "  --image <name>     VNC-wrapped image (required)"
            echo "  --name <name>      Container name (default: cobot-amd64-vnc)"
            echo "  --port <port>      VNC port (default: 5910)"
            echo "  --disable-vnc      Disable VNC server"
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

if [ -z "$IMAGE_NAME" ]; then
    echo "Error: --image is required"
    echo "Usage: $0 --image cobot-amd64-vnc"
    exit 1
fi

# Get user info (matches variables used in config/mounts)
_UID=$(id -u)
_GID=$(id -g)
_UNAME=$(id -un)
ROOT="$COBOT_ROOT"  # For compatibility with config/mounts
HOME="$HOME"  # Ensure HOME is available for mount expansion

# Build the podman run command
RUN_CMD=(
    podman run -d
    --name "$CONTAINER_NAME"
    --rm
)

# Calculate VNC port (display :3 = port 5903)
VNC_DISPLAY_NUM="${VNC_DISPLAY_NUM:-3}"
VNC_SERVER_PORT=$((5900 + VNC_DISPLAY_NUM))
VNC_TUNNEL_PORT="${VNC_PORT:-$VNC_SERVER_PORT}"

# Add environment variables
# Set DISPLAY to the VNC display so shell sessions work
RUN_CMD+=(
    -e VNC_ENABLED="$VNC_ENABLED"
    -e DISPLAY=":${VNC_DISPLAY_NUM}"
)

# GPU support (Jetson-aware)
if command -v nvpmodel &> /dev/null; then
    # On Jetson
    echo "Detected Jetson device, adding NVIDIA runtime..."
    RUN_CMD+=(
        --runtime nvidia
        --privileged
        --ipc host
        --pid host
        --cap-add SYS_PTRACE
    )
else
    # On AMD64 with NVIDIA GPU
    if command -v nvidia-smi &> /dev/null 2>&1; then
        echo "Detected NVIDIA GPU..."
        # Use --gpus instead of --device for better compatibility
        RUN_CMD+=(--gpus all)
    fi
fi

RUN_CMD+=(
    -e NVIDIA_VISIBLE_DEVICES=all
    -e NVIDIA_DRIVER_CAPABILITIES=graphics,utility,compute
)

# Network configuration
# Note: Using --net host means VNC is accessible on host IP:5901 directly
# No port mapping needed, but VNC port must be unique per container
RUN_CMD+=(
    --net host
    --group-add dialout
)

# Load mounts from cobot config
echo "Loading mount configuration from $COBOT_ROOT/config/mounts..."
while read -r line; do
    # Expand variables
    line=$(eval echo "$line")
    
    # Skip device mounts that don't exist (e.g., Jetson-specific devices on AMD64)
    if [[ $line == --device* ]]; then
        # Extract device path
        device_path=$(echo "$line" | sed 's/--device //')
        if [ ! -e "$device_path" ]; then
            echo "  Skipping non-existent device: $device_path"
            continue
        fi
    fi
    
    # Skip volume mounts where source doesn't exist (optional directories)
    if [[ $line == -v* ]]; then
        # Extract source path (before the colon)
        src_path=$(echo "$line" | sed 's/-v //' | cut -d: -f1)
        if [[ ! -z "$src_path" && ! -e "$src_path" ]]; then
            echo "  Skipping non-existent path: $src_path"
            continue
        fi
    fi
    
    RUN_CMD+=($line)
done < "$COBOT_ROOT/config/mounts"

# Add ulimit
RUN_CMD+=(--ulimit nofile=65536:65536)

# Add the image
RUN_CMD+=("$IMAGE_NAME")

# Display configuration
echo "=========================================="
echo "Starting Cobot VNC Container"
echo "=========================================="
echo "Image:          $IMAGE_NAME"
echo "Container:      $CONTAINER_NAME"
if [ "$VNC_ENABLED" = "1" ]; then
    echo "VNC:            Enabled (--net host mode)"
    echo "VNC Display:    :$VNC_DISPLAY_NUM"
    echo "VNC Port:       $VNC_SERVER_PORT (on host)"
    echo "VNC Password:   vncpass"
    echo ""
    echo "⚠️  Note: With --net host, VNC is on port $VNC_SERVER_PORT"
    echo "   Create SSH tunnel:"
    echo "   ssh -L $VNC_TUNNEL_PORT:localhost:$VNC_SERVER_PORT $_UNAME@$(hostname)"
else
    echo "VNC:            Disabled"
fi
echo "User:           $_UNAME (UID:$_UID, GID:$_GID)"
echo "=========================================="
echo ""

# Run the container
echo "Running: ${RUN_CMD[*]}"
echo ""
"${RUN_CMD[@]}"

CONTAINER_ID=$(podman ps -q --filter name="$CONTAINER_NAME")

echo ""
echo "✅ Container started: $CONTAINER_NAME (ID: $CONTAINER_ID)"
echo ""

if [ "$VNC_ENABLED" = "1" ]; then
    echo "📺 VNC Connection Instructions:"
    echo ""
    echo "1. Create SSH tunnel from your Mac:"
    echo "   ssh -L $VNC_TUNNEL_PORT:localhost:$VNC_SERVER_PORT $_UNAME@$(hostname)"
    echo ""
    echo "2. Connect to VNC on your Mac:"
    echo "   vnc://localhost:$VNC_TUNNEL_PORT"
    echo ""
    echo "   Password: vncpass"
    echo ""
fi

echo "Container Management:"
echo "  View logs:   podman logs -f $CONTAINER_NAME"
echo "  Open shell:  podman exec -it $CONTAINER_NAME bash"
echo "  Stop:        podman stop $CONTAINER_NAME"
echo ""
echo "Or use the container script:"
echo "  cd $COBOT_ROOT"
echo "  ./container shell --name $CONTAINER_NAME"
echo ""

