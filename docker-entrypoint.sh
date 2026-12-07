#!/bin/bash
# Rewire the apt-generated Jitsi configs for the deployed host on $PORT
# (Render terminates TLS and forwards plain HTTP to the container).
set -e

export DOMAIN="${DOMAIN:-${RENDER_EXTERNAL_HOSTNAME:-localhost}}"
export PORT="${PORT:-10000}"

python3 - <<'PY'
import os, pathlib, re

domain = os.environ["DOMAIN"]
port = os.environ["PORT"]

# --- nginx: serve plain HTTP on $PORT under the public DOMAIN -------------
site = pathlib.Path("/etc/nginx/sites-enabled/meet.jitsi.conf")
text = site.resolve().read_text()
# IPv6 listeners are dropped outright: Render forwards IPv4 HTTP only, and
# a leftover `listen [::]:443 ssl;` without a certificate stops nginx.
text = re.sub(r"^\s*listen\s+\[::\]:443\s+ssl[^;]*;\s*$", "", text, flags=re.M)
text = re.sub(r"^\s*listen\s+\[::\]:80;\s*$", "", text, flags=re.M)
text = re.sub(r"listen\s+443\s+ssl[^;]*;", f"listen {port};", text)
text = text.replace("listen 80;", "listen 8080;")
text = re.sub(r"^\s*ssl_certificate.*$", "", text, flags=re.M)
text = re.sub(r"^\s*ssl_trusted_certificate.*$", "", text, flags=re.M)
text = text.replace("server_name meet.jitsi;", f"server_name {domain};")
colibri = """
	location ~ ^/colibri-ws/([^/]*)/(.*) {
		proxy_pass http://127.0.0.1:9090/colibri-ws/$1/$2$is_args$args;
		proxy_http_version 1.1;
		proxy_set_header Upgrade $http_upgrade;
		proxy_set_header Connection $connection_upgrade;
		tcp_nodelay on;
	}
"""
# Insert the colibri location at the end of the first server block.
idx = text.find("\n}\n")
if idx != -1 and "/colibri-ws/" not in text:
    text = text[:idx] + colibri + text[idx:]
site.resolve().write_text(text)

# --- prosody: stay in the foreground under supervisord --------------------
cfg = pathlib.Path("/etc/prosody/prosody.cfg.lua")
body = cfg.read_text()
if not re.search(r"^daemonize\s*=", body, flags=re.M):
    cfg.write_text("daemonize = false\n" + body)

# --- videobridge: websocket transport for Render's HTTP-only port ---------
jvb_conf = pathlib.Path("/etc/jitsi/videobridge/jvb.conf")
body = jvb_conf.read_text()
if "colibri-ws" not in body and "websockets" not in body:
    body += f"""
videobridge.http-servers.public.port = 9090
videobridge.websockets {{
  enabled = true
  domain = "{domain}:443"
  server-id = "jvb"
  tls = true
}}
"""
    jvb_conf.write_text(body)

print(f"[entrypoint] nginx on :{port} for {domain}; prosody foreground; colibri-ws on")
PY

exec "$@"
