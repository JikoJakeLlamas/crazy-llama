#!/bin/sh
# Installs or updates the online server, and with a domain also the website, on an Ubuntu or Debian machine.
# Running matches end. The website and the server must come from the same version, so both are always updated.
# Usage: deploy/deploy-server.sh USER@SERVER_IP [DOMAIN]
set -eu
cd "$(dirname "$0")/.."
TARGET="${1:?Usage: deploy/deploy-server.sh USER@SERVER_IP [DOMAIN]}"
DOMAIN="${2:-}"
GODOT="${GODOT:-./tools/godot/Godot.app/Contents/MacOS/Godot}"
UPLOAD=build/upload
case "$DOMAIN" in *[!A-Za-z0-9.-]*) echo "Not a domain name: $DOMAIN"; exit 1 ;; esac

rm -rf "$UPLOAD"
mkdir -p "$UPLOAD"
"$GODOT" --headless --path game --export-pack Server "../$UPLOAD/server.pck"
[ -f "$UPLOAD/server.pck" ] || { echo "Server export failed"; exit 1; }
cp deploy/install-server.sh deploy/riot-rumble.service deploy/Caddyfile "$UPLOAD/"
if [ -n "$DOMAIN" ]; then
	GODOT="$GODOT" sh build-web.sh
	cp -R build/web "$UPLOAD/web"
fi

REMOTE="$(ssh "$TARGET" mktemp -d)"
scp -qr "$UPLOAD/." "$TARGET:$REMOTE/"
ssh "$TARGET" "SUDO=; [ \$(id -u) = 0 ] || SUDO=sudo; \$SUDO sh '$REMOTE/install-server.sh' '$REMOTE' '$DOMAIN'; result=\$?; rm -rf '$REMOTE'; exit \$result"
