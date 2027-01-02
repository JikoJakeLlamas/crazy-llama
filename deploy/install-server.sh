#!/bin/sh
# Runs on the server as root, started by deploy-server.sh: install-server.sh FOLDER_WITH_UPLOADED_FILES [DOMAIN]
set -eu
FILES="$1"
DOMAIN="${2:-}"
APP=/opt/riot-rumble
RELEASE=https://github.com/godotengine/godot/releases/download/4.8-stable

[ "$(id -u)" = 0 ] || { echo "Root is needed"; exit 1; }
case "$(uname -m)" in
	x86_64) BINARY=Godot_v4.8-stable_linux.x86_64; SHA=df6cc1aa1dab73ae61bfe9607a4cbcd8e9d8312f1c2792bc7234c2c3bb3b8893 ;;
	aarch64) BINARY=Godot_v4.8-stable_linux.arm64; SHA=0d9b5588338eec74d190e0b48f2c5667a67dbfc6571be2ef1372a1363fdda8eb ;;
	*) echo "No Godot for $(uname -m)"; exit 1 ;;
esac

install_packages() {
	apt-get update -q
	DEBIAN_FRONTEND=noninteractive apt-get install -yq --no-install-recommends "$@"
}

# Oracle's Ubuntu refuses everything but SSH in its own firewall.
open_port() {
	if command -v ufw >/dev/null && ufw status | grep -q "Status: active"; then ufw allow "$2/$1"; fi
	command -v iptables >/dev/null && iptables -S INPUT | grep -q REJECT || return 0
	iptables -C INPUT -p "$1" --dport "$2" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p "$1" --dport "$2" -j ACCEPT
	if command -v netfilter-persistent >/dev/null; then netfilter-persistent save; fi
}

install -d -m 755 "$APP"
if [ ! -x "$APP/godot" ]; then
	install_packages ca-certificates curl unzip libfontconfig1
	curl -fsSL -o "$FILES/godot.zip" "$RELEASE/$BINARY.zip"
	echo "$SHA  $FILES/godot.zip" | sha256sum -c -
	unzip -q "$FILES/godot.zip" -d "$FILES/godot"
	install -m 755 "$FILES/godot/$BINARY" "$APP/godot"
fi
id riotrumble >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin riotrumble
install -m 644 "$FILES/server.pck" "$APP/server.pck.new"
mv "$APP/server.pck.new" "$APP/server.pck"

if [ -n "$DOMAIN" ]; then
	command -v caddy >/dev/null || install_packages caddy
	install -d -m 755 "$APP/web"
	install -m 644 "$FILES"/web/* "$APP/web/"
	sed "s/^DOMAIN /$DOMAIN /" "$FILES/Caddyfile" > "$FILES/Caddyfile.ready"
	caddy validate --adapter caddyfile --config "$FILES/Caddyfile.ready"
	install -m 644 "$FILES/Caddyfile.ready" /etc/caddy/Caddyfile
fi

[ "${SKIP_SERVICE:-}" = 1 ] && exit 0
install -m 644 "$FILES/riot-rumble.service" /etc/systemd/system/riot-rumble.service
open_port udp 7777
systemctl daemon-reload
systemctl enable riot-rumble
systemctl restart riot-rumble
if [ -n "$DOMAIN" ]; then
	open_port tcp 80
	open_port tcp 443
	systemctl enable caddy
	systemctl restart caddy
fi
sleep 5
journalctl -u riot-rumble -n 5 --no-pager
systemctl is-active --quiet riot-rumble || { echo "The game server did not start"; exit 1; }
echo "Riot Rumble server is running on UDP 7777"
if [ -n "$DOMAIN" ]; then
	systemctl is-active --quiet caddy || { journalctl -u caddy -n 20 --no-pager; echo "The website did not start"; exit 1; }
	echo "Website: https://$DOMAIN (the first certificate can take a minute)"
fi
