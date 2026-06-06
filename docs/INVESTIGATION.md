# PROJECT_HISTORY.md

# Canon GM2070 macOS Driver Investigation Log

## Purpose

This document records the complete investigation history that led to the decision to build a custom macOS printing solution for the Canon PIXMA GM2070.

The purpose is to provide future developers, AI agents, and researchers with full context regarding:

* Hardware involved
* Operating systems involved
* What has been tested
* What has failed
* Why a custom solution is being considered

---

# Initial Problem

User owns:

* Canon PIXMA GM2070
* Apple MacBook Pro
* Windows Laptop

Goal:

Print from macOS to the Canon GM2070.

Problem:

Canon does not provide a macOS driver for the GM2070.

Official downloads available only for:

* Windows
* Linux

No macOS package exists.

---

# Environment

## Printer

Model:

Canon PIXMA GM2070

Series:

Canon GM2000

---

## macOS

Version:

macOS Tahoe 26.5

---

## Windows

Used for testing and printer setup.

Printing works correctly on Windows.

---

# Phase 1 – Wi-Fi Setup

Initially printer Wi-Fi was not enabled.

A network configuration page was printed.

Results showed:

Wireless LAN: Disabled

Infrastructure Mode: Disabled

Access Point Mode: Disabled

Printer not connected to network.

---

# Wi-Fi Configuration

Printer was configured using Canon software on Windows.

After setup:

Wireless LAN: Enabled

Infrastructure: Enabled

SSID: VISION BROADBAND 2.4G

Connection: Active

Signal Strength: 80%

Link Quality: 92%

Authentication: WPA2-PSK

Encryption: AES

IP Address:

192.168.1.12

Gateway:

192.168.1.1

Diagnostic Result:

No problem

Result Code:

c-0

---

# Observation

Printer successfully joined the Wi-Fi network.

This eliminated:

* Router issue
* Wi-Fi issue
* Authentication issue

---

# Phase 2 – Network Reachability

From macOS:

ping 192.168.1.12

Result:

Success

0% packet loss

---

# Observation

Mac can reach printer.

Networking works.

---

# Phase 3 – Printer Web Server Test

Command:

curl http://192.168.1.12

Result:

Canon HTML page returned.

---

# Observation

Printer web interface is reachable.

Network communication works.

---

# Phase 4 – Bonjour Discovery

Command:

lpinfo -v

Result:

dnssd://Canon GM2000 series._pdl-datastream._tcp.local

---

# Observation

Bonjour discovery works.

Printer advertises itself correctly.

---

# Phase 5 – macOS Printer Discovery

Printer appears in:

System Settings
→ Printers & Scanners

However:

No official Canon driver available.

macOS only provides:

* Auto Select
* Select Software

No Canon GM2070 profile exists.

---

# Phase 6 – Generic Driver Tests

## Generic PostScript

Configuration:

Generic PostScript Printer

Result:

Job enters queue.

Job disappears.

No printing.

No printer activity.

Failure.

---

## Generic PCL

Configuration:

Generic PCL Printer

Result:

Job enters queue.

Job disappears.

No printing.

No printer activity.

Failure.

---

# Observation

GM2070 does not accept generic PostScript or PCL.

---

# Phase 7 – IPP Tests

Printer added via:

IPP

Result:

Printer not responding.

Failure.

---

# Phase 8 – Socket Printing

Printer added via:

socket://192.168.1.12/

Result:

Queue active.

Jobs sent.

No output.

Failure.

---

# Phase 9 – AirPrint Investigation

Expected:

AirPrint support.

Observed:

No AirPrint profile detected.

No AirPrint option available.

Printer advertises:

_pdl-datastream

Not AirPrint.

---

# Observation

Printer appears not to expose AirPrint.

---

# Phase 10 – Gutenprint Installation

Installed:

Gutenprint v5.3.4

Available drivers included:

* Canon PIXMA G2000
* Canon PIXMA G2002
* Canon PIXMA G2100
* Canon PIXMA G2200
* Canon PIXMA G3000

No GM2000 or GM2070 profile exists.

---

# Phase 11 – Gutenprint G2000 Test

Selected:

Canon PIXMA G2000 - CUPS+Gutenprint v5.3.4

Result:

Queue progresses:

0%
→ 51%
→ 60%
→ 100%

Printer power light blinks.

No paper feed.

No print head movement.

No mechanical activity.

No output.

Failure.

---

# Observation

This was the closest result achieved.

Printer acknowledged incoming data.

However print engine never started.

Suggests:

Protocol similarity exists.

But generated raster data is not accepted.

---

# Phase 12 – USB Testing

A USB hub became available.

Printer connected directly via USB.

---

# Observation

macOS immediately detected printer hardware.

This confirms:

USB communication works.

Hardware identification works.

---

# Driver Availability

Even via USB:

No GM2070 driver available.

Only Gutenprint G2000 profile available.

---

# Phase 13 – USB + Gutenprint Test

Configuration:

USB
+
Canon PIXMA G2000 Gutenprint

Result:

Same behavior as network.

Queue progresses.

Printer reports:

Printer not responding.

No mechanical activity.

No output.

Failure.

---

# Critical Finding

Failure occurs on:

* Wi-Fi
* IPP
* Socket
* Bonjour
* USB

This strongly suggests:

Problem is not connectivity.

Problem is driver/protocol compatibility.

---

# Linux Driver Investigation

Canon provides:

IJ Printer Driver Ver. 5.90

Available as:

* Source Package
* Debian Package
* RPM Package

No macOS package exists.

---

# Working Hypothesis

Printer requires Canon-specific raster generation.

Current macOS drivers cannot generate valid printer commands.

Likely architecture:

Application
→ CUPS
→ Canon Raster Filter
→ Canon Protocol
→ Printer

Missing component:

Canon Raster Filter / Protocol Generator

---

# Why Custom Development Is Being Considered

All practical user-level solutions have been exhausted:

✓ Wi-Fi configured
✓ Network reachable
✓ Bonjour working
✓ USB working
✓ Generic PostScript tested
✓ Generic PCL tested
✓ Gutenprint tested
✓ IPP tested
✓ Socket printing tested

No successful print achieved.

Remaining options:

1. Port Canon Linux driver to macOS
2. Extract usable PPDs from Linux package
3. Build CUPS compatibility layer
4. Reverse engineer protocol from Windows/Linux drivers

---

# Current Conclusion

The Canon GM2070 appears effectively unsupported on modern macOS systems.

Evidence strongly indicates:

* Connectivity is functional.
* Discovery is functional.
* Job transmission is functional.
* Driver compatibility is not functional.

Future work should focus on:

* Linux source package analysis
* PPD extraction
* CUPS filter development
* Protocol investigation

rather than further printer configuration troubleshooting.

End of document.
