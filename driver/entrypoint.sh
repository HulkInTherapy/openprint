#!/bin/bash
set -e

export PPD=/usr/share/cups/model/canongm2000.ppd
export LD_LIBRARY_PATH=/usr/lib/x86_64-linux-gnu:/usr/lib/cups/filter:$LD_LIBRARY_PATH

exec /usr/lib/cups/filter/rastertocanonij "$@"
