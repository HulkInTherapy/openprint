#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
DOCKER_IMAGE="canon-gm2070-driver"
FILTER_NAME="canon_gm2070_filter"
PPD_NAME="Canon_GM2070.ppd"
PRINTER_NAME="Canon_GM2070"
PRINTER_IP="192.168.1.12"

CUPS_FILTER_DIR="/usr/libexec/cups/filter"
CUPS_PPD_DIR="/etc/cups/ppd"
CUPS_MODEL_DIR="/usr/share/cups/model"

echo "=== OpenGM2070 Driver Installer ==="
echo ""

# Check Docker
if ! command -v docker >/dev/null 2>&1; then
    echo "ERROR: Docker not found. Install Docker Desktop first."
    echo "  https://www.docker.com/products/docker-desktop/"
    exit 1
fi

if ! docker info >/dev/null 2>&1; then
    echo "ERROR: Docker daemon not running. Start Docker Desktop."
    exit 1
fi

# Build Docker image
echo "[1/4] Building Docker image (this takes a few minutes on first run)..."
if [ ! -d "$PROJECT_DIR/cnijfilter2-source-5.90-1" ]; then
    echo "ERROR: Canon source not found at $PROJECT_DIR/cnijfilter2-source-5.90-1"
    exit 1
fi

cp -r "$PROJECT_DIR/cnijfilter2-source-5.90-1" "$SCRIPT_DIR/cnijfilter2-source-5.90-1" 2>/dev/null || true

docker build --platform linux/amd64 -t "$DOCKER_IMAGE" "$SCRIPT_DIR"
BUILD_EXIT=$?

rm -rf "$SCRIPT_DIR/cnijfilter2-source-5.90-1" 2>/dev/null || true

if [ $BUILD_EXIT -ne 0 ]; then
    echo "ERROR: Docker build failed."
    exit 1
fi
echo "  Docker image built successfully."

# Install CUPS filter
echo "[2/4] Installing CUPS filter..."
sudo mkdir -p "$CUPS_FILTER_DIR"
sudo cp "$SCRIPT_DIR/$FILTER_NAME" "$CUPS_FILTER_DIR/$FILTER_NAME"
sudo chmod 755 "$CUPS_FILTER_DIR/$FILTER_NAME"
sudo chown root:wheel "$CUPS_FILTER_DIR/$FILTER_NAME"
echo "  Filter installed at $CUPS_FILTER_DIR/$FILTER_NAME"

# Install PPD
echo "[3/4] Installing PPD..."
sudo mkdir -p "$CUPS_MODEL_DIR"
sudo cp "$SCRIPT_DIR/$PPD_NAME" "$CUPS_MODEL_DIR/$PPD_NAME"
sudo chmod 644 "$CUPS_MODEL_DIR/$PPD_NAME"
echo "  PPD installed at $CUPS_MODEL_DIR/$PPD_NAME"

# Add printer
echo "[4/4] Adding printer..."
echo ""
echo "How is your printer connected?"
echo "  1) Wi-Fi / Network (IP: $PRINTER_IP)"
echo "  2) USB"
echo "  3) Skip (I'll add it manually)"
echo ""
read -r -p "Choose [1/2/3]: " CHOICE

case "$CHOICE" in
    1)
        DEVICE_URI="socket://${PRINTER_IP}:9100"
        echo "  Testing network connectivity..."
        if ping -c 1 -W 2 "$PRINTER_IP" >/dev/null 2>&1; then
            echo "  Printer reachable at $PRINTER_IP"
        else
            echo "  WARNING: Printer not responding at $PRINTER_IP"
            read -r -p "  Enter printer IP address: " PRINTER_IP
            DEVICE_URI="socket://${PRINTER_IP}:9100"
        fi
        ;;
    2)
        USB_URI=$(lpinfo -v 2>/dev/null | grep -i "canon" | grep -i "usb" | head -1 | awk '{print $2}')
        if [ -n "$USB_URI" ]; then
            DEVICE_URI="$USB_URI"
            echo "  Found USB printer: $DEVICE_URI"
        else
            echo "  No Canon USB printer detected."
            echo "  Make sure the printer is connected and powered on."
            echo "  You can add it manually later from System Settings."
            exit 0
        fi
        ;;
    3)
        echo ""
        echo "=== Installation complete ==="
        echo ""
        echo "To add the printer manually:"
        echo "  1. Open System Settings > Printers & Scanners"
        echo "  2. Click '+' to add a printer"
        echo "  3. Select your Canon GM2070"
        echo "  4. For 'Use', choose 'Select Software...'"
        echo "  5. Search for 'Canon GM2070'"
        echo ""
        exit 0
        ;;
    *)
        echo "Invalid choice."
        exit 1
        ;;
esac

# Remove existing printer if present
lpadmin -x "$PRINTER_NAME" 2>/dev/null || true

# Add the printer
lpadmin -p "$PRINTER_NAME" \
    -v "$DEVICE_URI" \
    -P "$CUPS_MODEL_DIR/$PPD_NAME" \
    -E \
    -D "Canon PIXMA GM2070" \
    -L "Network Printer"

# Set as default
lpadmin -d "$PRINTER_NAME" 2>/dev/null || true

# Enable
cupsenable "$PRINTER_NAME" 2>/dev/null || true
cupsaccept "$PRINTER_NAME" 2>/dev/null || true

echo ""
echo "=== Installation complete ==="
echo ""
echo "Printer '$PRINTER_NAME' has been added."
echo "Device URI: $DEVICE_URI"
echo ""
echo "To test, run:"
echo "  echo 'Hello World' | lp -d $PRINTER_NAME"
echo ""
echo "Or print from any macOS application."
echo ""
