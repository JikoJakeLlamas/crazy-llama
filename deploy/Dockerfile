# Build from the project root:  docker build -f deploy/Dockerfile -t crazy-llama .
# Run:                          docker run -d --restart unless-stopped -p 7777:7777/udp crazy-llama
FROM debian:stable-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL -o /tmp/g.zip https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_linux.x86_64.zip \
 && unzip /tmp/g.zip -d /opt && mv /opt/Godot_v4.8-stable_linux.x86_64 /opt/godot && rm /tmp/g.zip
RUN useradd -m llama
COPY --chown=llama game /srv/game
USER llama
RUN /opt/godot --headless --path /srv/game --import
EXPOSE 7777/udp
CMD ["/opt/godot", "--headless", "--path", "/srv/game", "--", "--server", "--port", "7777", "--rooms", "10", "--peers", "200"]
