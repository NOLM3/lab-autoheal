#!/bin/bash
# Bootstrap de lab-autoheal: instala la app (solo Python estándar) como servicio systemd.
# No usa apt ni pip: la instancia no tiene salida a Internet.
set -euo pipefail
exec > >(tee -a /var/log/lab-autoheal-bootstrap.log) 2>&1
echo "bootstrap inicio $(date -u +%FT%TZ)"

# Usuario de sistema sin shell para ejecutar el servicio.
id labapp >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin labapp

install -d -m 0755 /opt/lab-autoheal /etc/lab-autoheal
echo '${app_py_b64}' | base64 -d > /opt/lab-autoheal/app.py
echo '${config_json_b64}' | base64 -d > /etc/lab-autoheal/config.json
chmod 0644 /opt/lab-autoheal/app.py /etc/lab-autoheal/config.json

cat > /etc/systemd/system/lab-autoheal.service <<'UNIT'
[Unit]
Description=lab-autoheal app
After=network-online.target
Wants=network-online.target

[Service]
User=labapp
Group=labapp
ExecStart=/usr/bin/python3 -u /opt/lab-autoheal/app.py
Restart=always
RestartSec=2
StateDirectory=lab-autoheal
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now lab-autoheal.service

# Espera a que el servicio responda localmente antes de terminar el bootstrap.
for i in $(seq 1 30); do
  if python3 -c 'import urllib.request,sys; sys.exit(0 if urllib.request.urlopen("http://127.0.0.1/health",timeout=2).status==200 else 1)' 2>/dev/null; then
    echo "servicio listo tras $i intentos $(date -u +%FT%TZ)"
    exit 0
  fi
  sleep 2
done
echo "AVISO: el servicio no respondió en 60 s" >&2
systemctl status lab-autoheal --no-pager || true
