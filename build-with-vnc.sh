#!/bin/bash

# VNC Extension Builder
# Wraps any container image with VNC + XFCE4 desktop

set -e

# Default values
BASE_IMAGE=""
OUTPUT_IMAGE=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Parse arguments
show_usage() {
    cat << EOF
Usage: $0 --base-image <image> --output <output-image>

Wraps an existing container image with VNC + XFCE4 desktop environment.

Required Arguments:
  --base-image <image>    The base container image to wrap (e.g., osrf/ros:humble-desktop-full)
  --output <image>        The output image name (e.g., my-image:vnc)

Examples:
  # Wrap ROS2 Humble with VNC
  $0 --base-image osrf/ros:humble-desktop-full --output ros-humble:vnc

  # Wrap a custom built image
  $0 --base-image my-robot:latest --output my-robot:vnc

  # Wrap Jetson container
  $0 --base-image cobot:jetson --output cobot:jetson-vnc

After building, run with:
  ./run-with-vnc.sh <image-name> --port <vnc-port> [additional-podman-args]

EOF
    exit 1
}

# Parse command line arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --base-image)
            BASE_IMAGE="$2"
            shift 2
            ;;
        --output)
            OUTPUT_IMAGE="$2"
            shift 2
            ;;
        -h|--help)
            show_usage
            ;;
        *)
            echo "Unknown option: $1"
            show_usage
            ;;
    esac
done

# Validate required arguments
if [ -z "$BASE_IMAGE" ] || [ -z "$OUTPUT_IMAGE" ]; then
    echo "Error: Missing required arguments"
    show_usage
fi

# Check if base image exists
if ! podman image exists "$BASE_IMAGE"; then
    echo "Warning: Base image '$BASE_IMAGE' not found locally."
    echo "Podman will attempt to pull it during build."
fi

# Build the VNC-wrapped image
echo "=========================================="
echo "Building VNC-wrapped container"
echo "=========================================="
echo "Base image:   $BASE_IMAGE"
echo "Output image: $OUTPUT_IMAGE"
echo "=========================================="
echo ""

cd "$SCRIPT_DIR"

podman build \
    -f Containerfile.vnc-wrapper \
    --build-arg BASE_IMAGE="$BASE_IMAGE" \
    -t "$OUTPUT_IMAGE" \
    .

echo ""
echo "=========================================="
echo "✅ Build complete!"
echo "=========================================="
echo "Image: $OUTPUT_IMAGE"
echo ""
echo "To run with VNC enabled:"
echo "  ./run-with-vnc.sh $OUTPUT_IMAGE --port 5910"
echo ""
echo "Or manually:"
echo "  podman run -d \\"
echo "    --device nvidia.com/gpu=all \\"
echo "    -p 5910:5901 \\"
echo "    $OUTPUT_IMAGE"
echo ""

