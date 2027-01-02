# The online server in one container, for Render (see render.yaml) or any machine with Docker.
# Build from the project root:  docker build -f deploy/Dockerfile -t riot-rumble .
# Run:                          docker run -d -p 10000:10000 -p 7777:7777/udp riot-rumble
FROM debian:stable-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1
RUN set -eu; case "$(uname -m)" in \
  x86_64) file=Godot_v4.8-stable_linux.x86_64; sum=df6cc1aa1dab73ae61bfe9607a4cbcd8e9d8312f1c2792bc7234c2c3bb3b8893 ;; \
  aarch64) file=Godot_v4.8-stable_linux.arm64; sum=0d9b5588338eec74d190e0b48f2c5667a67dbfc6571be2ef1372a1363fdda8eb ;; \
  *) exit 1 ;; esac; \
  curl -fsSL -o /tmp/godot.zip "https://github.com/godotengine/godot/releases/download/4.8-stable/$file.zip"; \
  echo "$sum  /tmp/godot.zip" | sha256sum -c -; unzip -q /tmp/godot.zip -d /tmp; install -m 755 "/tmp/$file" /opt/godot
COPY game /src
RUN /opt/godot --headless --path /src --import && /opt/godot --headless --path /src --export-pack Server /opt/server.pck && test -s /opt/server.pck

FROM debian:stable-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates libfontconfig1 caddy bash && rm -rf /var/lib/apt/lists/* \
  && useradd -m riotrumble
COPY --from=build /opt/godot /opt/server.pck /opt/
COPY deploy/container.Caddyfile /etc/caddy/Caddyfile
COPY --chmod=755 deploy/container-start.sh /opt/start.sh
USER riotrumble
WORKDIR /home/riotrumble
ENV PORT=10000 ROOMS=10 PEERS=200
EXPOSE 10000 7777/udp
CMD ["/opt/start.sh"]
