#!/bin/bash
# Runs the game server and Caddy. When either stops, the container stops, so that the host starts it again.
set -u
/opt/godot --headless --main-pack /opt/server.pck -- --server --port 7777 --web-port 7780 --rooms "$ROOMS" --peers "$PEERS" &
caddy run --config /etc/caddy/Caddyfile --adapter caddyfile &
trap 'kill $(jobs -p); exit 0' TERM INT
wait -n
exit 1
