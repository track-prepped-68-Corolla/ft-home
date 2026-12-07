#!/bin/bash
# Run by linuxserver's /custom-cont-init.d hook (as root, before SABnzbd
# starts). SABnzbd shares gluetun's network namespace with qBittorrent, which
# owns 8080, so pin SABnzbd's web port to 8085 in [misc] of sabnzbd.ini.
# Only [misc] is touched: server entries have their own `port =` lines.
ini=/config/sabnzbd.ini
port=8085
if [ ! -f "$ini" ]; then
  printf '[misc]\nport = %s\n' "$port" > "$ini"
else
  awk -v p="$port" '
    /^\[/ { if (inmisc && !done) { print "port = " p; done = 1 }
            inmisc = ($0 == "[misc]") }
    inmisc && /^port *=/ { if (!done) { print "port = " p; done = 1 }; next }
    { print }
    END { if (!done) { if (!inmisc) print "[misc]"; print "port = " p } }
  ' "$ini" > "$ini.tmp" && cat "$ini.tmp" > "$ini" && rm -f "$ini.tmp"
fi
chown abc:abc "$ini" 2>/dev/null || true
