# OpenGM2070: Running Canon's Linux-Only Printer Driver on macOS via Docker

## A complete technical guide to making the Canon PIXMA GM2070 print on macOS — from first failed attempt to working driver

---

## Table of Contents

1. [The Problem](#the-problem)
2. [Environment](#environment)
3. [Everything We Tried That Failed](#everything-we-tried-that-failed)
4. [Why Nothing Worked: The Root Cause](#why-nothing-worked-the-root-cause)
5. [The Linux Driver: Source Code Analysis](#the-linux-driver-source-code-analysis)
6. [The Solution Architecture](#the-solution-architecture)
7. [Building the Docker Image](#building-the-docker-image)
8. [The CUPS Filter: Six Problems and Six Solutions](#the-cups-filter-six-problems-and-six-solutions)
9. [The Final Working System](#the-final-working-system)
10. [Complete File Listings](#complete-file-listings)
11. [Installation Guide](#installation-guide)
12. [Troubleshooting](#troubleshooting)
13. [Future Enhancements](#future-enhancements)
14. [macOS Compatibility Reference](#macos-compatibility-reference)

---

## The Problem

The **Canon PIXMA GM2070** (also known as GM2000 series) is a monochrome ink tank printer. Canon provides drivers for **Windows and Linux only** — there is no macOS driver and Canon has stated none is planned.

The printer hardware works perfectly. It prints fine from Windows. The Mac can discover it over both WiFi and USB. The problem is 100% software: macOS cannot generate the Canon-proprietary data format that the printer requires.

Without the correct protocol data, the printer receives the job, the LED blinks, progress shows 100% — but no paper feeds, no print head moves, nothing comes out.

---

## Environment

| Component | Detail |
|---|---|
| **Printer** | Canon PIXMA GM2070 (GM2000 series) |
| **Mac** | Apple Silicon (ARM64) |
| **macOS** | Tahoe 26.5 (Build 25F71) |
| **Printer IP** | DHCP-assigned (was 192.168.1.12, later changed to 192.168.1.11) |
| **Network** | WiFi, same subnet (192.168.1.x) |
| **USB** | Also connected and detected |
| **Docker Desktop** | v29.1.2 (with QEMU x86-64 emulation) |
| **Canon Linux driver source** | cnijfilter2-source-5.90-1 (IJ Printer Driver Ver. 5.90) |

### What the printer exposes on the network

- **Bonjour/mDNS**: `Canon GM2000 series._pdl-datastream._tcp.local`
- **Port 9100**: PDL datastream (raw socket printing)
- **Web interface**: HTTP on port 80 (Canon status page)
- **UUID**: `00000000-0000-1000-8000-00186b010a1c`
- **Hostname**: `F19686000000.local`

### Connectivity confirmed

```bash
# Bonjour discovery — always works
dns-sd -B _pdl-datastream._tcp local
# => Canon GM2000 series

# Web interface — returns Canon HTML page
curl http://192.168.1.12
# => 200 OK

# USB — immediately detected
lpinfo -v | grep canon
# => direct usb://Canon/GM2000%20series?serial=010A1C

# CUPS sees it via dnssd
lpinfo -v | grep canon
# => network dnssd://Canon%20GM2000%20series._pdl-datastream._tcp.local./?uuid=...
```

**Note**: ICMP ping often fails (the printer blocks it), and port 9100 sometimes appears closed to `nc` even when the printer is working. This is normal — don't use ping as a connectivity test. Use Bonjour discovery instead.

---

## Everything We Tried That Failed

### 1. Generic PostScript Driver
**What we did**: Added the printer in System Settings with "Generic PostScript Printer" driver.
**Result**: Jobs submitted, appeared to send, then disappeared. No output whatsoever.
**Why it failed**: The GM2070 does not understand PostScript. It requires Canon's proprietary raster protocol.

### 2. Generic PCL Driver
**What we did**: Selected "Generic PCL Laser Printer" in the driver list.
**Result**: Same as PostScript — jobs vanish, no output.
**Why it failed**: The GM2070 does not understand PCL either. Despite being a monochrome printer, it uses Canon's proprietary format.

### 3. IPP (Internet Printing Protocol)
**What we did**: Tried `ipp://192.168.1.12/ipp/print` and `ipps://` variants.
**Result**: "Printer not responding" errors.
**Why it failed**: The GM2070 does not implement IPP. It only supports raw socket printing on port 9100.

### 4. Socket printing with generic drivers
**What we did**: Used `socket://192.168.1.12:9100` with various generic drivers.
**Result**: Data sent successfully (the backend reported no errors), but the printer produced no output.
**Why it failed**: The transport worked perfectly — data reached the printer. But the data content (PostScript/PCL raster) was incomprehensible to the printer. This confirmed the problem was the data format, not connectivity.

### 5. AirPrint
**What we did**: Checked if the printer advertises AirPrint capabilities.
**Result**: No AirPrint service found.
**Why it failed**: Canon did not implement AirPrint on the GM2070.

### 6. Gutenprint with G2000 profile
**What we did**: Installed Gutenprint (open-source printer driver collection). Selected the Canon G2000 profile, the closest match to the GM2070.
**Result**: **Closest to working** — the printer LED blinked, the job showed 100% progress in CUPS, suggesting the printer was receiving and partially parsing the data. But NO paper fed, NO print head moved, NO output.
**Why it failed**: Gutenprint generates raster data in a format close to but not identical to what Canon printers expect. The printer recognized enough to acknowledge the job but not enough to actually execute it.

### 7. USB + Gutenprint
**What we did**: Connected via USB and tried Gutenprint again, ruling out network-related issues.
**Result**: Identical failure — LED blinks, progress 100%, no output.
**Why it confirmed**: The problem is definitively the data format/protocol, not the transport layer.

### Key Insight from Failed Attempts

The Gutenprint result was the most informative failure. The printer partially recognized the data but couldn't execute it. This told us:

1. The transport works (both WiFi and USB)
2. The printer expects a specific raster + command format
3. Generic raster formats are not accepted
4. We need Canon's exact proprietary protocol generator

---

## Why Nothing Worked: The Root Cause

The Canon GM2070 requires data processed by **`libcnbpcnclapicom2.so`** — a proprietary, closed-source shared library that Canon distributes only as a pre-compiled **Linux x86-64 ELF binary**.

This library:
- **Cannot run on macOS** — it's a Linux ELF binary, not a Mach-O binary
- **Cannot run on ARM64 natively** — it's compiled for x86-64
- **Cannot be recompiled** — the source code is not available

The library takes PWG raster data and wraps it in Canon's proprietary protocol, which includes:
- Job start/end commands (either BJL text commands or XML/CLSS format)
- Paper size, media type, duplex, and color mode configuration commands
- Raster data blocks with CNDATA headers
- Printer time synchronization commands

---

## The Linux Driver: Source Code Analysis

### Source package
Canon's official **"IJ Printer Driver Ver. 5.90"** Linux source package: `cnijfilter2-source-5.90-1/`

### Directory structure

| Directory | Purpose |
|---|---|
| `rastertocanonij/` | CUPS filter entry point. Receives CUPS raster, forks `tocnpwg \| tocanonij` |
| `tocnpwg/` | Converts CUPS raster to PWG raster with Canon CNDATA headers |
| `tocanonij/` | Reads PWG raster, calls Canon proprietary library to generate protocol |
| `cmdtocanonij3/` | CUPS command filter for maintenance (clean, status). GM2000 uses v3 |
| `ppd/` | PPD files for 90+ Canon printer models |
| `com/libs_bin64/` | **Proprietary binary libraries** (Linux x86-64 ELF) |

### Data flow (how Linux prints to this printer)

```
Application
    |
CUPS (rasterizes to CUPS raster format, RGB 8-bit, 600dpi)
    |
rastertocanonij (CUPS filter, reads PPD options, forks child pipeline)
    |
tocnpwg (converts CUPS raster -> PWG raster with CNDATA header)
    | (pipe)
tocanonij (loads libcnbpcnclapicom2.so via dlopen, generates Canon protocol)
    |
Canon protocol data stream -> printer port 9100 or USB
```

### The proprietary libraries

Located in `com/libs_bin64/`:

| File | Size | Purpose |
|---|---|---|
| `libcnbpcnclapicom2.so.5.0.0` | 142KB | Canon Command Language API — THE critical library |
| `libcnbpnet20.so.1.0.0` | 118KB | Network communication library |
| `libcnbpnet30.so.1.0.0` | 48KB | Network communication v3 |
| `libcnnet2.so.1.2.4` | 41KB | Core network library |

### Functions called from the proprietary library

`tocanonij` loads these via `dlsym()` (from `tocanonij/src/main.c`):

```c
CNCL_GetSetConfigurationCommand        // Sets paper size, media type, duplex, color mode
CNCL_GetSendDataPWGRasterCommand       // Creates header for PWG raster data block
CNCL_GetPrintCommand                   // Generates start/end job commands
CNCL_GetStringWithTagFromFile          // Reads capability data from PPD
CNCL_GetSetPageConfigurationCommand    // Sets page config (next page on/off)
CNCL_MakeBJLSetTimeJob                 // Sets printer time
CNCL_GetProtocol                       // Determines protocol version (1=BJL, 2=XML/CLSS)
CNCL_MakeCommand_StartJob3             // Protocol v2: XML start job command
CNCL_MakeCommand_SetJobConfiguration   // Protocol v2: job configuration command
```

### CNDATA header format

Defined in `tocanonij/src/cndata_def.h`:

```c
#define MAGIC_NUMBER_FOR_CNIJPWG  0x12340001

typedef struct cndata {
    long  magic_num;     // 0x12340001 for PWG raster
    long  image_size;    // Size of following image data in bytes
    short next_page;     // 1 = more pages follow, 0 = last page
    short page_num;      // Current page number
    long  reserve[13];   // Reserved (52 bytes of padding)
} CNDATA;  // Total: 64 bytes
```

### PPD: canongm2000.ppd

Key configuration:
- Resolution: 600 dpi, Color: RGB 8-bit, Grayscale: default ON
- Duplex: supported (long-side, short-side)
- Paper sizes: Letter, Legal, A4, A5, B5, Postcard, envelopes, business card
- Contains encoded `CNIJ-IVEC-CAPABILITY` data critical for protocol generation

**Parameter mapping** (PPD option -> numeric ID):
```
Paper:   Letter->1, Legal->2, A5->3, A4->4, B5->7
Media:   plain->1, envelope->17, ijpostcard->13, highres->15
Color:   grayscale(true)->2, color(false)->1
Duplex:  none->1, tumble->2, notumble->2
```

---

## The Solution Architecture

Since the proprietary library is a Linux x86-64 binary, we run it inside Docker with QEMU emulation.

```
macOS Application (Pages, Chrome, Word, etc.)
    | Cmd+P
macOS CUPS (rasterizes document to CUPS raster, 600dpi, RGB 8-bit)
    | pipes raster to filter
canon_gm2070_filter (shell script, CUPS filter)
    | uses Docker Engine API via curl
    | (because macOS CUPS sandbox blocks Docker CLI execution)
    | connects via socat proxy at /tmp/canon_docker.sock
    | (because CUPS sandbox blocks access to user home directory)
Docker container (linux/amd64, QEMU emulated on ARM64)
    | rastertocanonij -> tocnpwg | tocanonij
    | (with real Canon libcnbpcnclapicom2.so)
Canon protocol data
    | extracted from container via Docker archive API
    | (because bind mounts don't work with CUPS sandbox temp dirs)
macOS CUPS backend
    | dnssd:// URI (auto-resolves printer IP via Bonjour)
    | (because DHCP changes the printer's IP address)
Canon GM2070 Printer -> Printed Page
```

### Why each layer exists

Each layer solves a specific platform restriction that a simpler approach hit:

1. **Docker instead of native**: The `.so` is Linux x86-64 ELF. Cannot run on macOS.
2. **Docker API via curl instead of `docker run`**: CUPS sandbox gives "Operation not permitted" when `_lp` tries to execute Docker CLI (app bundle binary).
3. **socat proxy**: CUPS sandbox blocks access to Docker socket in user home directory.
4. **Archive API instead of bind mounts**: CUPS writes to `/private/var/spool/cups/tmp/` which Docker Desktop doesn't share.
5. **Args file instead of JSON interpolation**: User names with spaces ("Meghavi Rao") and special chars in titles break JSON.
6. **Bonjour URI instead of fixed IP**: Printer IP changes on DHCP lease renewal.

---

## Building the Docker Image

### Dockerfile

```dockerfile
FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y \
    build-essential autoconf automake libtool libtool-bin pkg-config \
    libcups2-dev libcupsimage2-dev libxml2-dev cups \
    && rm -rf /var/lib/apt/lists/*

COPY cnijfilter2-source-5.90-1 /build/cnijfilter2-source-5.90-1
WORKDIR /build/cnijfilter2-source-5.90-1

RUN cd tocnpwg && ./autogen.sh --prefix=/usr/local && make && make install && cd ..
RUN cd tocanonij && ./autogen.sh --prefix=/usr/local && make && make install && cd ..
RUN cd rastertocanonij && ./autogen.sh --prefix=/usr --enable-progpath=/usr/local/bin && make && make install && cd ..
RUN cd cmdtocanonij3 && ./autogen.sh --prefix=/usr --datadir=/usr/local/share \
    LDFLAGS="-L/build/cnijfilter2-source-5.90-1/com/libs_bin64" && make && make install && cd ..

RUN cp com/libs_bin64/libcnbpcnclapicom2.so.5.0.0 /usr/lib/x86_64-linux-gnu/ && \
    ln -sf libcnbpcnclapicom2.so.5.0.0 /usr/lib/x86_64-linux-gnu/libcnbpcnclapicom2.so && \
    cp com/libs_bin64/libcnbpnet20.so.1.0.0 /usr/lib/x86_64-linux-gnu/ && \
    ln -sf libcnbpnet20.so.1.0.0 /usr/lib/x86_64-linux-gnu/libcnbpnet20.so && \
    cp com/libs_bin64/libcnbpnet30.so.1.0.0 /usr/lib/x86_64-linux-gnu/ && \
    ln -sf libcnbpnet30.so.1.0.0 /usr/lib/x86_64-linux-gnu/libcnbpnet30.so && \
    cp com/libs_bin64/libcnnet2.so.1.2.4 /usr/lib/x86_64-linux-gnu/ && \
    ln -sf libcnnet2.so.1.2.4 /usr/lib/x86_64-linux-gnu/libcnnet2.so && ldconfig

RUN mkdir -p /usr/share/cups/model && cp ppd/canongm2000.ppd /usr/share/cups/model/
RUN cp /usr/local/bin/tocnpwg /usr/lib/cups/filter/ && \
    cp /usr/local/bin/tocanonij /usr/lib/cups/filter/ && \
    cp /usr/lib/x86_64-linux-gnu/libcnbpcnclapicom2.so /usr/lib/cups/filter/

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh
ENTRYPOINT ["/entrypoint.sh"]
```

### Build issues encountered

1. **Missing `libxml2-dev`**: Canon's docs don't list it, but `tocnpwg/src/mkpset.c` needs `<libxml/xmlwriter.h>`. Fatal build error without it.
2. **Missing `libtool-bin` and `pkg-config`**: Required by autotools but not in original Dockerfile.
3. **Docker Hub connectivity**: Intermittent. Keep `--platform` on the build command, not in FROM line, to use cached base images.

### Build command

```bash
docker build --platform linux/amd64 -t canon-gm2070-driver .
# Takes ~3-5 minutes. Image size: ~251MB.
```

---

## The CUPS Filter: Six Problems and Six Solutions

### Problem 1: Docker CLI not in PATH
**Symptom**: `Docker not found`
**Fix**: Use full path `/usr/local/bin/docker`. But this led to Problem 2.

### Problem 2: Docker CLI blocked by macOS sandbox
**Symptom**: `/usr/local/bin/docker: Operation not permitted`
**Root cause**: CUPS filters run as `_lp` (uid=26). macOS blocks `_lp` from executing app bundle binaries. Docker CLI is at `/Applications/Docker.app/Contents/Resources/bin/docker`.
**Fix**: Use Docker Engine REST API via `/usr/bin/curl --unix-socket` instead of Docker CLI.

### Problem 3: Docker socket inaccessible
**Symptom**: `Docker socket not found at /var/run/docker.sock`
**Root cause**: Socket symlinks to `/Users/zebra/.docker/run/docker.sock`. CUPS sandbox categorically denies access to user home directories — even with `chmod o+x`. Confirmed: `sudo -u _lp` works from shell but NOT from CUPS filter (sandbox is stricter than user permissions).
**Fix**: `socat` proxy at `/tmp/canon_docker.sock` running as LaunchDaemon.

### Problem 4: Can't write to /tmp from CUPS filter
**Symptom**: `No such file or directory` and `cannot create temp file for here document`
**Root cause**: CUPS sandbox restricts writes to `$TMPDIR` (`/private/var/spool/cups/tmp/`). Also, bash heredocs need temp files.
**Fix**: Use `$TMPDIR` for all writes. Replace heredocs with string variables.

### Problem 5: Docker bind mounts fail
**Symptom**: `Failed to start container: HTTP 500`
**Root cause**: Docker Desktop doesn't share `/private/var/spool/cups/tmp/`. Deadlock: CUPS can only write there, Docker can only mount from `/Users`/`/tmp`.
**Fix**: Use Docker Archive API (`PUT/GET /containers/{id}/archive`) to copy files in/out via tar streams. No filesystem sharing needed.

### Problem 6: JSON breaks with user data
**Symptom**: `invalid JSON: invalid character ' ' in string escape code`
**Root cause**: CUPS user "Meghavi Rao" (space), titles with special chars, options with spaces — all break JSON when interpolated.
**Fix**: Write CUPS args to `args.txt`, copy into container via archive API. JSON contains only static strings.

---

## The Final Working System

### Installed components

| Component | Location | Survives reboot? |
|---|---|---|
| CUPS filter | `/usr/libexec/cups/filter/canon_gm2070_filter` | Yes |
| Docker proxy daemon | `/Library/LaunchDaemons/com.canon.docker-proxy.plist` | Yes |
| Proxy script | `/usr/local/bin/canon_docker_proxy` | Yes |
| Docker image | `canon-gm2070-driver:latest` (251MB) | Yes |
| Printer queue | `Canon_GM2070` (default) via Bonjour | Yes |
| Docker Desktop | Login item (auto-start) | Yes |

### Performance
- First print after reboot: ~15-30 seconds (Docker + QEMU cold start)
- Subsequent prints: ~5-10 seconds
- A single A4 page: ~98MB CUPS raster at 600dpi RGB

---

## Complete File Listings

### canon_gm2070_filter

```bash
#!/bin/bash
DOCKER_IMAGE="canon-gm2070-driver"
DOCKER_SOCK="/var/run/docker.sock"
CURL="/usr/bin/curl"
API="http://localhost/v1.44"

log_info() { echo "INFO:[canon_gm2070] $*" >&2; }
log_error() { echo "ERROR:[canon_gm2070] $*" >&2; }

if [ $# -lt 5 ] || [ $# -gt 6 ]; then
    log_error "Usage: $0 job-id user title copies options [file]"
    exit 1
fi
JOB_ID="$1"; USER="$2"; TITLE="$3"; COPIES="$4"; OPTIONS="$5"; FILE="${6:-}"

for SOCK in "$DOCKER_SOCK" "/tmp/canon_docker.sock"; do
    [ -S "$SOCK" ] && { DOCKER_SOCK="$SOCK"; break; }
done
[ ! -S "$DOCKER_SOCK" ] && { log_error "Docker not available."; exit 1; }

WORK="${TMPDIR:-/private/var/spool/cups/tmp}/canon_$$"
mkdir -p "$WORK"
INPUT="$WORK/input.ras"

CONTAINER_ID=""
cleanup() {
    [ -n "$CONTAINER_ID" ] && $CURL -s --unix-socket "$DOCKER_SOCK" -X DELETE \
        "$API/containers/$CONTAINER_ID?force=true" >/dev/null 2>&1
    rm -rf "$WORK"
}
trap cleanup EXIT

if [ -n "$FILE" ] && [ "$FILE" != "-" ]; then cp "$FILE" "$INPUT"; else cat > "$INPUT"; fi

log_info "Processing job $JOB_ID ($(stat -f%z "$INPUT" 2>/dev/null) bytes)"
printf '%s\n' "$JOB_ID" "$USER" "$TITLE" "$COPIES" "$OPTIONS" > "$WORK/args.txt"

CREATE_JSON='{"Image":"'"$DOCKER_IMAGE"'","Entrypoint":["/bin/sh","-c"],"Cmd":["exec /entrypoint.sh $(sed -n 1p /tmp/args.txt) \"$(sed -n 2p /tmp/args.txt)\" \"$(sed -n 3p /tmp/args.txt)\" $(sed -n 4p /tmp/args.txt) \"$(sed -n 5p /tmp/args.txt)\" < /tmp/input.ras > /tmp/output.bin 2>/tmp/stderr.log"]}'

CREATE_RESP=$($CURL -s --unix-socket "$DOCKER_SOCK" -X POST -H "Content-Type: application/json" \
    -d "$CREATE_JSON" "$API/containers/create?platform=linux/amd64" 2>&1)
CONTAINER_ID=$(echo "$CREATE_RESP" | sed -n 's/.*"Id":"\([^"]*\)".*/\1/p')
[ -z "$CONTAINER_ID" ] && { log_error "Create failed: $CREATE_RESP"; exit 1; }

TAR_INPUT="$WORK/input.tar"
(cd "$WORK" && /usr/bin/tar cf "$TAR_INPUT" input.ras args.txt)
COPY_CODE=$($CURL -s -o /dev/null -w "%{http_code}" --unix-socket "$DOCKER_SOCK" \
    -X PUT -H "Content-Type: application/x-tar" --data-binary "@$TAR_INPUT" \
    "$API/containers/$CONTAINER_ID/archive?path=/tmp" 2>&1)
[ "$COPY_CODE" != "200" ] && { log_error "Copy failed: HTTP $COPY_CODE"; exit 1; }
rm -f "$TAR_INPUT"

START_CODE=$($CURL -s -o /dev/null -w "%{http_code}" --unix-socket "$DOCKER_SOCK" \
    -X POST "$API/containers/$CONTAINER_ID/start" 2>&1)
[ "$START_CODE" != "204" ] && [ "$START_CODE" != "304" ] && { log_error "Start failed: HTTP $START_CODE"; exit 1; }

WAIT_RESP=$($CURL -s --max-time 300 --unix-socket "$DOCKER_SOCK" \
    -X POST "$API/containers/$CONTAINER_ID/wait" 2>&1)
CONTAINER_EXIT=$(echo "$WAIT_RESP" | sed -n 's/.*"StatusCode":\([0-9]*\).*/\1/p')

if [ "${CONTAINER_EXIT:-1}" != "0" ]; then
    STDERR=$($CURL -s --unix-socket "$DOCKER_SOCK" \
        "$API/containers/$CONTAINER_ID/archive?path=/tmp/stderr.log" 2>/dev/null | /usr/bin/tar xf - -O 2>/dev/null)
    log_error "Filter failed (exit $CONTAINER_EXIT): $STDERR"; exit 1
fi

$CURL -s --unix-socket "$DOCKER_SOCK" \
    "$API/containers/$CONTAINER_ID/archive?path=/tmp/output.bin" 2>/dev/null | /usr/bin/tar xf - -O 2>/dev/null

log_info "Job $JOB_ID complete"
exit 0
```

### canon_docker_proxy.sh

```bash
#!/bin/bash
SOCAT=/opt/homebrew/bin/socat
PROXY_SOCK=/tmp/canon_docker.sock
DOCKER_SOCK=/Users/zebra/.docker/run/docker.sock

while true; do
    rm -f "$PROXY_SOCK"
    while [ ! -S "$DOCKER_SOCK" ]; do sleep 5; done
    $SOCAT UNIX-LISTEN:$PROXY_SOCK,fork,mode=0777 UNIX-CONNECT:$DOCKER_SOCK
    sleep 2
done
```

### com.canon.docker-proxy.plist

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
    "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>com.canon.docker-proxy</string>
    <key>ProgramArguments</key><array><string>/usr/local/bin/canon_docker_proxy</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>StandardErrorPath</key><string>/var/log/canon_docker_proxy.log</string>
</dict>
</plist>
```

### entrypoint.sh

```bash
#!/bin/bash
set -e
export PPD=/usr/share/cups/model/canongm2000.ppd
export LD_LIBRARY_PATH=/usr/lib/x86_64-linux-gnu:/usr/lib/cups/filter:$LD_LIBRARY_PATH
exec /usr/lib/cups/filter/rastertocanonij "$@"
```

---

## Installation Guide

### Prerequisites
- macOS on Apple Silicon or Intel
- Docker Desktop installed and running
- Homebrew installed
- Canon cnijfilter2-source-5.90-1 source package

### Step-by-step

```bash
# 1. Install socat
brew install socat

# 2. Build Docker image
cd ~/macos_canon_driver/driver
docker build --platform linux/amd64 -t canon-gm2070-driver .

# 3. Install CUPS filter
sudo cp canon_gm2070_filter /usr/libexec/cups/filter/
sudo chmod 755 /usr/libexec/cups/filter/canon_gm2070_filter
sudo chown root:wheel /usr/libexec/cups/filter/canon_gm2070_filter

# 4. Install Docker socket proxy
sudo cp canon_docker_proxy.sh /usr/local/bin/canon_docker_proxy
sudo chmod 755 /usr/local/bin/canon_docker_proxy
sudo cp com.canon.docker-proxy.plist /Library/LaunchDaemons/
sudo chown root:wheel /Library/LaunchDaemons/com.canon.docker-proxy.plist
sudo launchctl load /Library/LaunchDaemons/com.canon.docker-proxy.plist

# 5. Add the printer (Bonjour for auto IP resolution)
PRINTER_URI=$(lpinfo -v 2>/dev/null | grep "Canon.*GM2000.*dnssd" | awk '{print $2}')
sudo lpadmin -p Canon_GM2070 -v "$PRINTER_URI" -P Canon_GM2070.ppd -E \
    -D "Canon PIXMA GM2070" -L "Network Printer"
lpoptions -d Canon_GM2070

# 6. Add Docker Desktop to login items
osascript -e 'tell application "System Events" to make login item at end with properties {path:"/Applications/Docker.app", hidden:true}'

# 7. Test
echo "Hello World" | lp
```

---

## Troubleshooting

| Problem | Solution |
|---|---|
| Printer unavailable | IP changed. Switch to Bonjour: `sudo lpadmin -p Canon_GM2070 -v "$(lpinfo -v \| grep Canon.*dnssd \| awk '{print $2}')"` |
| Jobs stuck | `cancel -a Canon_GM2070` |
| Docker not available | Open Docker Desktop. Restart proxy: `sudo launchctl unload /Library/LaunchDaemons/com.canon.docker-proxy.plist && sudo launchctl load /Library/LaunchDaemons/com.canon.docker-proxy.plist` |
| Docker image missing | Rebuild: `cd ~/macos_canon_driver/driver && docker build --platform linux/amd64 -t canon-gm2070-driver .` |
| Check logs | `tail -50 /var/log/cups/error_log \| grep canon` |
| Check proxy | `sudo launchctl list \| grep canon` (should show PID + exit 0) |

---

## Future Enhancements

1. **AirPrint Server** — Advertise as AirPrint, enable iPhone/iPad printing
2. **Cloud Printing** — Web upload interface for remote printing
3. **Booklet/Zine Maker** — Auto page imposition for folded booklets
4. **Poster Printing** — Tile images across multiple pages
5. **Printer Dashboard** — Ink levels and status via SNMP
6. **Network Print Server** — Share with any device on the network

---

## macOS Compatibility Reference

### Works on macOS
| Component | Why |
|---|---|
| CUPS, PPD files, Bonjour | Native to macOS |
| Socket printing (port 9100) | Standard TCP |
| Docker Desktop | Hypervisor.framework + QEMU |
| curl with Unix sockets | System binary, allowed in CUPS sandbox |
| socat, tar | Installable/system tools |
| Shell scripts as CUPS filters | Fully supported |

### Does NOT work on macOS
| Component | Why |
|---|---|
| `libcnbpcnclapicom2.so` | Linux ELF x86-64, not Mach-O |
| Docker CLI from CUPS filters | Sandbox blocks app bundle binaries |
| Docker socket from CUPS filters | Sandbox blocks user home directory |
| `/usr/share/cups/model/` writing | SIP blocks it |
| Bind mounts from CUPS temp dirs | Docker doesn't share that path |
| Heredocs in CUPS filters | Sandbox blocks temp file creation |
| PostScript/PCL/Gutenprint | Printer doesn't understand these formats |
| AirPrint/IPP | Canon didn't implement them |

---

*Built June 2026 on macOS Tahoe, Apple Silicon. If Canon says "not supported" — now you know there's another way.*
