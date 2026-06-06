# OpenPrint

**Run Linux-only printer drivers on macOS using Docker.**

Your printer works on Windows. It works on Linux. Canon (or your manufacturer) says "macOS not supported." OpenPrint fixes that.

This project provides a working CUPS filter that routes print jobs through a Docker container running the real Linux driver. No emulation hacks, no protocol guessing — the actual manufacturer driver processes your data, and CUPS sends it to the printer.

Built and tested with the **Canon PIXMA GM2070**, but the architecture works for any printer that has a Linux driver and no macOS support.

---

## How It Works

```
macOS Application (Pages, Chrome, Word, etc.)
    |  Cmd+P
macOS CUPS (rasterizes document to CUPS raster)
    |
CUPS filter (shell script)
    |  Docker Engine API via curl
Docker container (linux/amd64, QEMU on Apple Silicon)
    |  Canon's real Linux driver pipeline
    |  rastertocanonij -> tocnpwg | tocanonij
Proprietary protocol data
    |
Printer -> Printed page
```

The trick: macOS can't run Linux `.so` libraries natively, but Docker Desktop includes QEMU emulation that runs x86-64 Linux binaries on Apple Silicon. We package Canon's entire Linux driver toolchain in a container and call it from a CUPS filter using Docker's REST API (because the CUPS sandbox blocks the Docker CLI).

---

## Supported Printers

The Canon IJ Printer Driver v5.90 includes PPD files for **89 printer models**. If your Canon printer is on this list and doesn't have a macOS driver, this project can make it work.

| Series | Models |
|--------|--------|
| **PIXMA E** | E200, E300, E3100, E3300, E4200, E460, E470, E480 |
| **PIXMA G** | G3000, G3010, G4000, G4010, G5000, G5080, G6000, G6080 |
| **PIXMA GM** | GM2000, GM2080 |
| **MAXIFY iB** | iB4000, iB4100 |
| **PIXMA iP** | iP110 |
| **MAXIFY MB** | MB2000, MB2100, MB2300, MB2700, MB5000, MB5100, MB5300, MB5400 |
| **PIXMA MG** | MG2900, MG3000, MG3600, MG5600, MG5700, MG6600, MG6800, MG6900, MG7500, MG7700 |
| **PIXMA MX** | MX490 |
| **PIXMA TR** | TR4500, TR703, TR7500, TR7530, TR8500, TR8530, TR8580, TR9530 |
| **PIXMA TS** | TS200, TS300, TS3100, TS3300, TS5000, TS5100, TS5300, TS5380, TS6000, TS6100, TS6130, TS6180, TS6200, TS6230, TS6280, TS6300, TS6330, TS6380, TS700, TS708, TS7330, TS8000, TS8100, TS8130, TS8180, TS8200, TS8230, TS8280, TS8300, TS8330, TS8380, TS9000, TS9100, TS9180, TS9500, TS9580 |
| **PIXMA XK** | XK50, XK60, XK70, XK80 |

> **Don't see your printer?** If Canon provides a Linux driver for it, the same approach applies. See [Adapting for Other Printers](#adapting-for-other-printers) below.

---

## Quick Start

### Prerequisites

- macOS (Apple Silicon or Intel)
- [Docker Desktop](https://www.docker.com/products/docker-desktop/) installed and running
- [Homebrew](https://brew.sh/) installed

### Install

```bash
# Clone the repo
git clone https://github.com/HulkInTherapy/openprint.git
cd openprint

# Install socat (needed for Docker socket proxy)
brew install socat

# Run the installer
cd driver
chmod +x install.sh
./install.sh
```

The installer will:
1. Build the Docker image (~3-5 minutes first time, ~251MB)
2. Install the CUPS filter
3. Install the PPD file
4. Walk you through adding the printer (WiFi, USB, or manual)

### Test

```bash
echo "Hello World" | lp -d Canon_GM2070
```

Or print from any macOS application — the printer will appear in the standard print dialog.

### Set Up the Docker Socket Proxy (Survives Reboots)

The CUPS sandbox blocks direct access to Docker's socket. A small `socat` proxy bridges the gap:

```bash
# Install the LaunchDaemon (runs at boot)
sudo cp driver/canon_docker_proxy.sh /usr/local/bin/canon_docker_proxy
sudo chmod 755 /usr/local/bin/canon_docker_proxy
sudo cp driver/com.canon.docker-proxy.plist /Library/LaunchDaemons/
sudo chown root:wheel /Library/LaunchDaemons/com.canon.docker-proxy.plist
sudo launchctl load /Library/LaunchDaemons/com.canon.docker-proxy.plist
```

### Add Docker Desktop to Login Items

Docker Desktop needs to be running for printing to work:

```bash
osascript -e 'tell application "System Events" to make login item at end with properties {path:"/Applications/Docker.app", hidden:true}'
```

---

## Performance

| Scenario | Time |
|----------|------|
| First print after reboot | ~15-30 seconds (Docker + QEMU cold start) |
| Subsequent prints | ~5-10 seconds |
| A4 page at 600dpi RGB | ~98MB CUPS raster |

---

## Architecture Deep Dive

Every layer exists because a simpler approach hit a specific macOS restriction:

| Layer | Why It Exists |
|-------|---------------|
| **Docker** | Canon's `.so` is a Linux ELF x86-64 binary — can't run on macOS |
| **Docker API via curl** | CUPS sandbox blocks the Docker CLI (app bundle binary) |
| **socat proxy** | CUPS sandbox blocks Docker socket in user home directory |
| **Archive API** | Docker can't bind-mount CUPS temp dirs (`/private/var/spool/cups/tmp/`) |
| **Args file** | User names with spaces and special chars in titles break JSON |
| **Bonjour URI** | Printer IP changes on DHCP lease renewal |

For the full technical story — every failed attempt, every sandbox wall, every workaround — see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

---

## Adapting for Other Printers

This project is a reference implementation for the Canon GM2070, but the pattern works for **any printer that has a Linux driver but no macOS driver**.

### For Another Canon Printer

If your Canon printer is in the [supported list](#supported-printers):

1. Find your printer's PPD file in `cnijfilter2-source-5.90-1/ppd/`
2. Copy it to `driver/` and rename it (e.g., `Canon_TS8300.ppd`)
3. Update `driver/entrypoint.sh` to point to your PPD:
   ```bash
   export PPD=/usr/share/cups/model/canonyourmodel.ppd
   ```
4. Update `driver/Dockerfile` to copy your PPD:
   ```dockerfile
   RUN cp ppd/canonyourmodel.ppd /usr/share/cups/model/
   ```
5. Rebuild the Docker image and re-run `install.sh`

### For a Non-Canon Printer

The same architecture applies to any manufacturer:

1. **Get the Linux driver source** — download from the manufacturer's website
2. **Build it in Docker** — create a Dockerfile that compiles the driver on Linux
3. **Write a CUPS filter** — adapt `canon_gm2070_filter` to call your driver's pipeline
4. **Create a PPD** — use the manufacturer's PPD or create one
5. **Install** — same proxy + filter + PPD installation

The key insight: if a printer works on Linux, the driver binaries exist. Docker lets you run those Linux binaries on macOS. The CUPS filter bridges macOS printing to the Docker container.

### What You'll Need to Figure Out

- **The driver's data pipeline** — what commands process raster data into the printer's protocol
- **PPD configuration** — paper sizes, resolutions, color modes your printer supports
- **Protocol transport** — port 9100 (socket), USB, or IPP

---

## Project Structure

```
openprint-macos/
├── README.md
├── LICENSE
├── driver/
│   ├── Dockerfile              # Builds Linux container with Canon driver
│   ├── entrypoint.sh           # Container entry point
│   ├── canon_gm2070_filter     # CUPS filter (macOS side)
│   ├── Canon_GM2070.ppd        # Printer description file
│   ├── canon_docker_proxy.sh   # Docker socket proxy for CUPS
│   ├── com.canon.docker-proxy.plist  # LaunchDaemon for proxy
│   └── install.sh              # One-command installer
├── cnijfilter2-source-5.90-1/  # Canon Linux driver source (GPL)
│   ├── tocnpwg/                # CUPS raster -> PWG raster converter
│   ├── tocanonij/              # PWG raster -> Canon protocol (uses proprietary .so)
│   ├── rastertocanonij/        # CUPS filter entry point
│   ├── ppd/                    # PPD files for 89 Canon models
│   └── com/libs_bin64/         # Proprietary binary libraries (x86-64)
└── docs/
    ├── INVESTIGATION.md        # Complete log of everything we tried
    └── ARCHITECTURE.md         # Technical deep dive and design decisions
```

---

## Troubleshooting

| Problem | Solution |
|---------|----------|
| "Printer not responding" | Printer IP changed. Re-add with Bonjour: `sudo lpadmin -p Canon_GM2070 -v "$(lpinfo -v 2>/dev/null \| grep 'Canon.*GM2000.*dnssd' \| awk '{print $2}')"` |
| Jobs stuck in queue | `cancel -a Canon_GM2070` |
| "Docker not available" | Start Docker Desktop. Check proxy: `sudo launchctl list \| grep canon` |
| Docker image missing | Rebuild: `cd driver && ./install.sh` |
| Nothing prints, no errors | Check CUPS logs: `tail -50 /var/log/cups/error_log \| grep canon` |
| Proxy not running | Restart it: `sudo launchctl unload /Library/LaunchDaemons/com.canon.docker-proxy.plist && sudo launchctl load /Library/LaunchDaemons/com.canon.docker-proxy.plist` |
| Ping fails to printer | Normal — many Canon printers block ICMP. Use Bonjour: `dns-sd -B _pdl-datastream._tcp local` |

---

## Contributing

This project started because one printer didn't have a macOS driver. But there are hundreds of printers in the same situation — Linux driver available, macOS support nonexistent.

Ways to contribute:

- **Test with your printer** — if you get another Canon model working, open a PR with your PPD and any config changes
- **Port another manufacturer** — adapt the architecture for HP, Epson, Brother, or any other brand with Linux-only drivers
- **Improve performance** — the Docker cold-start is the main bottleneck; ideas for pre-warming or caching welcome
- **Better installer** — a GUI installer or Homebrew formula would make adoption easier
- **Documentation** — if you hit a wall and figured it out, document it for the next person

### Opening an Issue

Include:
- Your printer model
- macOS version
- Docker Desktop version
- Output of `tail -50 /var/log/cups/error_log | grep canon`
- Whether the printer works from Linux or Windows

---

## Background

The full investigation log is in [docs/INVESTIGATION.md](docs/INVESTIGATION.md). The short version:

We tried everything — Generic PostScript, Generic PCL, IPP, AirPrint, socket printing, Gutenprint, USB — nothing worked. The printer receives jobs, the LED blinks, the queue shows 100% progress, but nothing prints. The root cause: Canon printers require data processed by a proprietary Linux library (`libcnbpcnclapicom2.so`) that only exists as a pre-compiled x86-64 ELF binary.

The solution: run that binary where it was designed to run (Linux), connected to macOS via Docker and CUPS.

---

## License

Our wrapper code (CUPS filter, installer, proxy, Dockerfile) is [MIT licensed](LICENSE).

Canon's driver source (`cnijfilter2-source-5.90-1/`) is distributed under the [GNU General Public License](cnijfilter2-source-5.90-1/tocnpwg/COPYING). The proprietary binary libraries in `com/libs_bin64/` are distributed by Canon Inc. under their own terms.
