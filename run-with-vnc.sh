#!/bin/bash

# VNC Container Runner
# Runs a VNC-wrapped container with appropriate GPU and port settings

set -e

# Default values
IMAGE_NAME=""
CONTAINER_NAME=""
VNC_PORT="5910"
VNC_ENABLED="1"
GPU_ENABLED="auto"
EXTRA_ARGS=()
MOUNT_WORKSPACE=""

# Parse arguments
show_usage() {
    cat << EOF
Usage: $0 <image-name> [options]

Runs a VNC-wrapped container with GPU access and port forwarding.

Required Arguments:
  <image-name>            The VNC-wrapped container image to run

Options:
  --name <name>           Container name (default: auto-generated from image)
  --port <port>           Host VNC port to expose (default: 5910)
  --workspace <path>      Mount workspace directory (optional)
  --disable-vnc           Disable VNC server (run container normally)
  --no-gpu                Disable GPU passthrough (skip NVIDIA devices)
  --help                  Show this help message

Additional podman run arguments can be passed after the options.

Examples:
  # Run with default settings (VNC on port 5910)
  $0 ros-humble:vnc

  # Run with custom port and container name
  $0 ros-humble:vnc --name my-ros-vnc --port 5911

  # Run with workspace mounted
  $0 my-robot:vnc --workspace ~/robot_ws --port 5912

  # Run without VNC (just the base container)
  $0 my-robot:vnc --disable-vnc

  # Run with additional podman arguments
  $0 ros-humble:vnc --port 5910 -- -v /data:/data:ro -e MY_VAR=value

Connect to VNC:
  Direct: <server-hostname>:<port>
  Tunnel: ssh -L <port>:localhost:<port> user@server

EOF
    exit 1
}

# Parse command line arguments
if [ $# -eq 0 ]; then
    show_usage
fi

IMAGE_NAME="$1"
shift

while [[ $# -gt 0 ]]; do
    case $1 in
        --name)
            CONTAINER_NAME="$2"
            shift 2
            ;;
        --port)
            VNC_PORT="$2"
            shift 2
            ;;
        --workspace)
            MOUNT_WORKSPACE="$2"
            shift 2
            ;;
        --disable-vnc)
            VNC_ENABLED="0"
            shift
            ;;
        --no-gpu)
            GPU_ENABLED="no"
            shift
            ;;
        -h|--help)
            show_usage
            ;;
        --)
            shift
            EXTRA_ARGS=("$@")
            break
            ;;
        *)
            echo "Unknown option: $1"
            show_usage
            ;;
    esac
done

# Generate container name if not provided
if [ -z "$CONTAINER_NAME" ]; then
    CONTAINER_NAME="${IMAGE_NAME//[\/:]/-}-container"
fi

# Check if image exists
if ! podman image exists "$IMAGE_NAME"; then
    echo "Error: Image '$IMAGE_NAME' not found."
    echo "Build it first with: ./build-with-vnc.sh --base-image <base> --output $IMAGE_NAME"
    exit 1
fi

# Build the podman run command
RUN_CMD=(
    podman run -d
    --name "$CONTAINER_NAME"
    -e VNC_ENABLED="$VNC_ENABLED"
)

# Add GPU support if available and not disabled (optional)
if [ "$GPU_ENABLED" = "no" ]; then
    echo "GPU support disabled by user"
elif [ -e /dev/nvidia0 ]; then
    echo "Detected NVIDIA GPU, adding GPU support..."
    # Add all NVIDIA devices
    for device in /dev/nvidia[0-9]* /dev/nvidiactl /dev/nvidia-modeset /dev/nvidia-uvm /dev/nvidia-uvm-tools; do
        if [ -c "$device" ]; then
            RUN_CMD+=(--device "$device:$device")
        fi
    done
    # Add NVIDIA capabilities directory if it exists
    if [ -d /dev/nvidia-caps ]; then
        for cap in /dev/nvidia-caps/nvidia-cap*; do
            if [ -c "$cap" ]; then
                RUN_CMD+=(--device "$cap:$cap")
            fi
        done
    fi
    # Add NVIDIA environment variables
    RUN_CMD+=(
        -e NVIDIA_VISIBLE_DEVICES=all
        -e NVIDIA_DRIVER_CAPABILITIES=graphics,utility,compute
    )
else
    echo "No NVIDIA GPU detected, running without GPU support..."
fi

# Add port mapping if VNC is enabled
if [ "$VNC_ENABLED" = "1" ]; then
    RUN_CMD+=(-p "${VNC_PORT}:5901")
fi

# Add workspace mount if specified
if [ -n "$MOUNT_WORKSPACE" ]; then
    if [ ! -d "$MOUNT_WORKSPACE" ]; then
        echo "Warning: Workspace directory '$MOUNT_WORKSPACE' does not exist."
        read -p "Create it? (y/N) " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            mkdir -p "$MOUNT_WORKSPACE"
        else
            exit 1
        fi
    fi
    RUN_CMD+=(-v "${MOUNT_WORKSPACE}:/root/ros_ws:Z")
fi

# Add any extra arguments
if [ ${#EXTRA_ARGS[@]} -gt 0 ]; then
    RUN_CMD+=("${EXTRA_ARGS[@]}")
fi

# Add the image name
RUN_CMD+=("$IMAGE_NAME")

# Display what we're about to run
echo "=========================================="
echo "Starting VNC Container"
echo "=========================================="
echo "Image:          $IMAGE_NAME"
echo "Container name: $CONTAINER_NAME"
if [ "$VNC_ENABLED" = "1" ]; then
    echo "VNC port:       localhost:$VNC_PORT → container:5901"
    echo "VNC password:   vncpass"
else
    echo "VNC:            Disabled"
fi
if [ -n "$MOUNT_WORKSPACE" ]; then
    echo "Workspace:      $MOUNT_WORKSPACE → /root/ros_ws"
fi
echo "=========================================="
echo ""

# Run the container
"${RUN_CMD[@]}"

echo ""
echo "✅ Container started: $CONTAINER_NAME"
echo ""

if [ "$VNC_ENABLED" = "1" ]; then
    echo "Connect to VNC:"
    echo "  Direct:  $(hostname):$VNC_PORT"
    echo "  Tunnel:  ssh -L $VNC_PORT:localhost:$VNC_PORT $(whoami)@$(hostname)"
    echo "           then connect to localhost:$VNC_PORT"
    echo ""
    echo "Password: vncpass"
    echo ""
fi

echo "Container management:"
echo "  View logs:   podman logs -f $CONTAINER_NAME"
echo "  Open shell:  podman exec -it $CONTAINER_NAME bash"
echo "  Stop:        podman stop $CONTAINER_NAME"
echo "  Remove:      podman rm $CONTAINER_NAME"
echo ""

