#!/bin/bash
set -e

# Script to download and extract Raspberry Pi OS sysroot for cross-compilation
# Usage: ./download-rpi-sysroot.sh [arch] [output-dir]

ARCH=${1:-armhf}  # armhf (32-bit) or arm64 (64-bit)
OUTPUT_DIR=${2:-/opt/rpi-sysroot}
TEMP_DIR=$(mktemp -d)

echo "=== Raspberry Pi OS Sysroot Downloader ==="
echo "Architecture: $ARCH"
echo "Output directory: $OUTPUT_DIR"
echo "Temporary directory: $TEMP_DIR"
echo ""

# Determine the correct image URL based on architecture
if [ "$ARCH" = "armhf" ]; then
    IMAGE_URL="https://downloads.raspberrypi.org/raspios_lite_armhf/images/raspios_lite_armhf-2024-07-04/2024-07-04-raspios-bookworm-armhf-lite.img.xz"
    IMAGE_NAME="raspios-bookworm-armhf-lite.img.xz"
elif [ "$ARCH" = "arm64" ]; then
    IMAGE_URL="https://downloads.raspberrypi.org/raspios_lite_arm64/images/raspios_lite_arm64-2024-07-04/2024-07-04-raspios-bookworm-arm64-lite.img.xz"
    IMAGE_NAME="raspios-bookworm-arm64-lite.img.xz"
else
    echo "Error: Unknown architecture '$ARCH'. Use 'armhf' or 'arm64'."
    exit 1
fi

# Create output directory
sudo mkdir -p "$OUTPUT_DIR"

# Download Raspberry Pi OS image
echo "Downloading Raspberry Pi OS image..."
cd "$TEMP_DIR"
curl -L -o "$IMAGE_NAME" "$IMAGE_URL"

# Extract the image
echo "Extracting image..."
xz -d "$IMAGE_NAME"
IMAGE_FILE="${IMAGE_NAME%.xz}"

# Get partition information
echo "Analyzing image partitions..."
PARTITION_INFO=$(fdisk -l "$IMAGE_FILE" | grep "^${IMAGE_FILE}" | grep "Linux")
ROOT_PARTITION=$(echo "$PARTITION_INFO" | tail -n 1)
START_SECTOR=$(echo "$ROOT_PARTITION" | awk '{print $2}')
SECTOR_SIZE=512
OFFSET=$((START_SECTOR * SECTOR_SIZE))

echo "Root partition offset: $OFFSET bytes"

# Mount the root partition
MOUNT_DIR="$TEMP_DIR/mnt"
mkdir -p "$MOUNT_DIR"
echo "Mounting root partition..."
sudo mount -o loop,offset=$OFFSET "$IMAGE_FILE" "$MOUNT_DIR"

# Copy the sysroot
echo "Copying sysroot to $OUTPUT_DIR..."
sudo rsync -a \
    --exclude='/proc/*' \
    --exclude='/sys/*' \
    --exclude='/dev/*' \
    --exclude='/tmp/*' \
    --exclude='/run/*' \
    --exclude='/var/cache/*' \
    --exclude='/var/tmp/*' \
    "$MOUNT_DIR/" "$OUTPUT_DIR/"

# Fix symbolic links to be relative instead of absolute
echo "Fixing symbolic links..."
sudo find "$OUTPUT_DIR" -type l -lname '/*' | while read -r link; do
    TARGET=$(readlink "$link")
    LINK_DIR=$(dirname "$link")
    REL_PATH=$(realpath --relative-to="$LINK_DIR" "$OUTPUT_DIR$TARGET" 2>/dev/null || echo "$TARGET")
    if [ "$REL_PATH" != "$TARGET" ]; then
        sudo ln -sf "$REL_PATH" "$link"
        echo "  Fixed: $link -> $REL_PATH"
    fi
done

# Unmount
echo "Cleaning up..."
sudo umount "$MOUNT_DIR"
rm -rf "$TEMP_DIR"

# Set permissions
sudo chmod -R a+rX "$OUTPUT_DIR"

echo ""
echo "=== Sysroot extraction complete! ==="
echo "Sysroot location: $OUTPUT_DIR"
echo ""
echo "You can now use this sysroot for cross-compilation with:"
echo "  export RPI_SYSROOT=$OUTPUT_DIR"
echo "  export PKG_CONFIG_PATH=\$RPI_SYSROOT/usr/lib/$ARCH-linux-gnu/pkgconfig:\$RPI_SYSROOT/usr/share/pkgconfig"
echo "  export PKG_CONFIG_SYSROOT_DIR=\$RPI_SYSROOT"