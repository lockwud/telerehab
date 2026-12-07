#!/usr/bin/env bash
# Fill the XMPP passwords in .env with fresh random values.
set -euo pipefail
cd "$(dirname "$0")"

[ -f .env ] || { echo "Copy .env.example to .env first." >&2; exit 1; }

gen() { openssl rand -hex 16; }

python3 - <<'PY'
import re, secrets, pathlib
p = pathlib.Path(".env")
s = p.read_text()
for key in ["XMPP_PASSWORD", "XMPP_AUTH_PASSWORD", "JICOFO_AUTH_PASSWORD", "JVB_AUTH_PASSWORD"]:
    value = secrets.token_hex(16)
    s, n = re.subn(rf"^{key}=.*$", f"{key}={value}", s, flags=re.M)
    if n == 0:
        s += f"\n{key}={value}\n"
p.write_text(s)
print("Passwords written to .env (keep it secret, never commit it).")
PY
