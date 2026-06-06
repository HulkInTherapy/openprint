#!/bin/bash
# Proxies Docker socket to /tmp/canon_docker.sock for CUPS filter access.
# Runs as LaunchDaemon. Waits for Docker socket, then proxies with socat.
#
# Why: macOS CUPS sandbox blocks access to Docker's socket in user home
# directories. This proxy exposes it at /tmp/ where CUPS filters can reach it.

SOCAT=/opt/homebrew/bin/socat
PROXY_SOCK=/tmp/canon_docker.sock

# Auto-detect Docker socket location
find_docker_sock() {
    for sock in \
        /var/run/docker.sock \
        "$HOME/.docker/run/docker.sock" \
        /Users/*/.docker/run/docker.sock \
        "$HOME/.colima/default/docker.sock"; do
        # shellcheck disable=SC2086
        for expanded in $sock; do
            [ -S "$expanded" ] && echo "$expanded" && return
        done
    done
}

while true; do
    rm -f "$PROXY_SOCK"
    DOCKER_SOCK=""
    while [ -z "$DOCKER_SOCK" ]; do
        DOCKER_SOCK=$(find_docker_sock)
        [ -z "$DOCKER_SOCK" ] && sleep 5
    done
    $SOCAT UNIX-LISTEN:$PROXY_SOCK,fork,mode=0777 UNIX-CONNECT:$DOCKER_SOCK
    sleep 2
done
