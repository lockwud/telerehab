# All-in-one Jitsi Meet for a single Render web service (experimental).
#
# Installs the upstream Debian packages (nginx + prosody + jicofo +
# videobridge) into one image and runs them under supervisord. This exists
# so the repo can be deployed as ONE Docker web service instead of the
# four-service blueprint in render.yaml.
#
# Reality check: Jitsi needs real memory (the free 512 MB instance will
# OOM — use at least a 1 CPU / 2 GB plan) and Render exposes a single HTTP
# port with no public UDP, so media relies on the TCP/WebSocket fallback
# configured in docker-entrypoint.sh. For production reliability prefer
# the VPS docker-compose.yml path. See README.md.

FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=Africa/Accra

# Build-time install. policy-rc.d stops packages from trying to start
# services via sysvinit/systemd during the build; supervisord runs them.
# The hostname is seeded as the internal "meet.jitsi": the public DOMAIN
# only rewrites nginx's server_name at container start, so all internal
# XMPP names stay consistent regardless of the deployed host.
#
# The download.jitsi.org mirror is slow/flaky from some networks (seen
# locally: apt retrying a 40 MB package), so every apt call gets generous
# timeouts and retries, and the install is split into two layers so a
# failure in the Jitsi set does not redo the base packages.
ENV APT_OPTS="-o Acquire::Retries=5 -o Acquire::http::Timeout=120 -o Acquire::https::Timeout=120"

RUN apt-get $APT_OPTS update \
 && apt-get $APT_OPTS install -y --no-install-recommends \
      ca-certificates curl gnupg supervisor python3 procps tzdata \
      nginx-full lua5.4 \
 && curl -fsSL --retry 5 https://prosody.im/files/prosody-debian-packages.key \
      -o /usr/share/keyrings/prosody-debian-packages.key \
 && echo "deb [signed-by=/usr/share/keyrings/prosody-debian-packages.key] https://packages.prosody.im/debian bookworm main" \
      > /etc/apt/sources.list.d/prosody.list \
 && curl -fsSL --retry 5 https://download.jitsi.org/jitsi-key.gpg.key \
      | gpg --dearmor -o /usr/share/keyrings/jitsi-keyring.gpg \
 && echo "deb [signed-by=/usr/share/keyrings/jitsi-keyring.gpg] https://download.jitsi.org stable/" \
      > /etc/apt/sources.list.d/jitsi-stable.list \
 && printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d \
 && chmod +x /usr/sbin/policy-rc.d \
 && echo "127.0.0.1 meet.jitsi" >> /etc/hosts \
 && echo "jitsi-meet jitsi-meet/hostname string meet.jitsi" | debconf-set-selections

RUN apt-get $APT_OPTS update \
 && apt-get $APT_OPTS install -y --no-install-recommends jitsi-meet \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/*

COPY supervisord.conf /etc/supervisor/conf.d/jitsi.conf
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

# Render forwards public HTTP to $PORT (default 10000); nginx is templated
# onto it by the entrypoint.
EXPOSE 10000

ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["supervisord", "-n", "-c", "/etc/supervisor/supervisord.conf"]
