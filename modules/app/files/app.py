#!/usr/bin/env python3
"""lab-autoheal: app mínima para probar autoescalamiento y autorremediación.

Solo biblioteca estándar. Rutas:
  GET  /            interfaz con botones
  GET  /health      200 normal, 503 si hay falla controlada (marcador local)
  GET  /api/check   identidad, versión y estado funcional (503 con falla)
  GET  /api/status  estado de carga y falla (200 aun con falla)
  POST /api/load    {"seconds": n, "workers": n, "confirm": "CARGA"}
  POST /api/stop    {}
  POST /api/fault   {"confirm": "FALLA <instance-id>"}
"""

import json
import multiprocessing
import os
import sys
import threading
import time
import urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CONFIG_PATH = os.environ.get("LAB_CONFIG", "/etc/lab-autoheal/config.json")
STATE_DIR = os.environ.get("STATE_DIRECTORY", "/var/lib/lab-autoheal")
FAULT_MARKER = os.path.join(STATE_DIR, "fault.json")
PORT = int(os.environ.get("LAB_PORT", "80"))
IMDS = "http://169.254.169.254/latest"
MAX_BODY = 4096


def utc_now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")[:-4] + "Z"


def log(event, **fields):
    print(json.dumps({"utc": utc_now(), "event": event, **fields}), flush=True)


def imds_identity():
    """Lee identidad con IMDSv2. Reintenta hasta 60 s; sin datos no arranca."""
    if os.environ.get("LAB_IDENTITY_JSON"):  # solo para pruebas locales
        return json.loads(os.environ["LAB_IDENTITY_JSON"])
    deadline = time.time() + 60
    last_error = None
    while time.time() < deadline:
        try:
            req = urllib.request.Request(
                f"{IMDS}/api/token",
                method="PUT",
                headers={"X-aws-ec2-metadata-token-ttl-seconds": "300"},
            )
            token = urllib.request.urlopen(req, timeout=2).read().decode()

            def get(path):
                r = urllib.request.Request(
                    f"{IMDS}/meta-data/{path}",
                    headers={"X-aws-ec2-metadata-token": token},
                )
                return urllib.request.urlopen(r, timeout=2).read().decode()

            return {
                "instance_id": get("instance-id"),
                "az": get("placement/availability-zone"),
                "private_ip": get("local-ipv4"),
                "instance_type": get("instance-type"),
            }
        except Exception as exc:  # noqa: BLE001 - se reintenta cualquier error de red
            last_error = repr(exc)
            time.sleep(2)
    log("imds_failed", error=last_error)
    sys.exit(1)


def burn(until):
    """Ocupa una CPU hasta el instante `until` (epoch)."""
    x = 0
    while time.time() < until:
        x = (x * 1103515245 + 12345) & 0x7FFFFFFF


class LoadManager:
    def __init__(self, max_seconds, max_workers):
        self.max_seconds = max_seconds
        self.max_workers = max_workers
        self.lock = threading.Lock()
        self.procs = []
        self.info = None  # dict con la activación actual o la última

    def active(self):
        with self.lock:
            self.procs = [p for p in self.procs if p.is_alive()]
            return bool(self.procs)

    def start(self, seconds, workers, instance_id):
        with self.lock:
            self.procs = [p for p in self.procs if p.is_alive()]
            if self.procs:
                return None, "ya hay una carga activa en esta instancia"
            end = time.time() + seconds
            load_id = f"load-{datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')}-{instance_id}"
            for _ in range(workers):
                p = multiprocessing.Process(target=burn, args=(end,), daemon=True)
                p.start()
                self.procs.append(p)
            self.info = {
                "load_id": load_id,
                "started_utc": utc_now(),
                "seconds": seconds,
                "workers": workers,
                "ends_utc": datetime.fromtimestamp(end, timezone.utc).isoformat(),
                "stopped_utc": None,
                "stop_reason": None,
            }
            threading.Thread(target=self._watch, args=(load_id,), daemon=True).start()
            return dict(self.info), None

    def _watch(self, load_id):
        while self.active():
            time.sleep(1)
        with self.lock:
            if self.info and self.info["load_id"] == load_id and not self.info["stopped_utc"]:
                self.info["stopped_utc"] = utc_now()
                self.info["stop_reason"] = "timer"
                log("load_stopped", load_id=load_id, reason="timer")

    def stop(self):
        with self.lock:
            alive = [p for p in self.procs if p.is_alive()]
            for p in alive:
                p.terminate()
            for p in alive:
                p.join(timeout=5)
            self.procs = []
            if alive and self.info and not self.info["stopped_utc"]:
                self.info["stopped_utc"] = utc_now()
                self.info["stop_reason"] = "operator"
                log("load_stopped", load_id=self.info["load_id"], reason="operator")
            return bool(alive), (dict(self.info) if self.info else None)

    def snapshot(self):
        active = self.active()
        with self.lock:
            return {"active": active, "last": dict(self.info) if self.info else None}


def read_fault():
    try:
        with open(FAULT_MARKER, encoding="utf-8") as fh:
            return json.load(fh)
    except FileNotFoundError:
        return None
    except (OSError, ValueError):
        # Marcador ilegible: se trata como falla presente (no se asume salud).
        return {"injected_utc": None, "note": "marcador ilegible"}


PAGE = """<!doctype html>
<html lang="es"><head><meta charset="utf-8"><title>lab-autoheal</title>
<style>
 body{font-family:system-ui,sans-serif;max-width:760px;margin:2rem auto;padding:0 1rem;color:#222}
 pre{background:#f4f4f4;padding:.8rem;overflow:auto} fieldset{margin:1rem 0}
 button{padding:.4rem .9rem;margin-top:.4rem} label{display:block;margin:.3rem 0}
</style></head><body>
<h1>lab-autoheal</h1>
<p>Respondió la instancia <b id="iid">…</b>. Cada acción se ejecuta en la instancia que recibe el POST.</p>
<pre id="check">cargando…</pre>
<fieldset><legend>Generar carga CPU</legend>
 <label>Segundos <input id="sec" type="number" min="5" value="300"></label>
 <label>Procesos <input id="wk" type="number" min="1" max="2" value="2"></label>
 <button onclick="act('/api/load',{seconds:+sec.value,workers:+wk.value,confirm:'CARGA'})">Generar carga</button>
 <button onclick="act('/api/stop',{})">Detener carga</button>
</fieldset>
<fieldset><legend>Falla controlada (503 persistente en /health)</legend>
 <label>Escriba <code>FALLA &lt;id&gt;</code> <input id="conf" size="30"></label>
 <button onclick="if(confirm('Inyectar falla en '+document.getElementById('iid').textContent+'?'))act('/api/fault',{confirm:conf.value})">Iniciar falla</button>
</fieldset>
<pre id="out"></pre>
<script>
async function refresh(){
  const r=await fetch('/api/status',{cache:'no-store'}); const j=await r.json();
  document.getElementById('iid').textContent=j.identity.instance_id;
  document.getElementById('check').textContent=JSON.stringify(j,null,2);
}
async function act(path,body){
  const r=await fetch(path,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});
  document.getElementById('out').textContent='HTTP '+r.status+'\\n'+await r.text(); refresh();
}
refresh(); setInterval(refresh,5000);
</script></body></html>"""


def make_handler(cfg, identity, loads):
    class Handler(BaseHTTPRequestHandler):
        server_version = "lab-autoheal"
        sys_version = ""

        def log_message(self, fmt, *args):
            log("http", client=self.client_address[0], line=fmt % args)

        def _send(self, code, payload, ctype="application/json"):
            body = payload if isinstance(payload, bytes) else (
                payload.encode() if isinstance(payload, str) else json.dumps(payload).encode()
            )
            self.send_response(code)
            self.send_header("Content-Type", f"{ctype}; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Instance-Id", identity["instance_id"])
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def _base(self):
            fault = read_fault()
            return {
                "project": cfg["project"],
                "app_version": cfg["app_version"],
                "build": cfg["build"],
                "identity": identity,
                "time_utc": utc_now(),
                "fault": fault,
                "functional": fault is None,
            }

        def _body(self):
            if self.headers.get("Content-Type", "").split(";")[0].strip() != "application/json":
                return None, "Content-Type debe ser application/json"
            length = int(self.headers.get("Content-Length") or 0)
            if length > MAX_BODY:
                return None, "cuerpo demasiado grande"
            try:
                data = json.loads(self.rfile.read(length) or b"{}")
            except ValueError:
                return None, "JSON inválido"
            if not isinstance(data, dict):
                return None, "se espera un objeto JSON"
            return data, None

        def do_GET(self):
            path = self.path.split("?")[0]
            if path == "/":
                self._send(200, PAGE, "text/html")
            elif path == "/health":
                if read_fault() is None:
                    self._send(200, "ok\n", "text/plain")
                else:
                    self._send(503, "fault\n", "text/plain")
            elif path == "/api/check":
                data = self._base()
                self._send(200 if data["functional"] else 503, data)
            elif path == "/api/status":
                data = self._base()
                data["load"] = loads.snapshot()
                data["limits"] = {
                    "max_load_seconds": cfg["max_load_seconds"],
                    "max_workers": cfg["max_workers"],
                }
                data["asg_name"] = cfg["asg_name"]
                self._send(200, data)
            else:
                self._send(404, {"error": "no encontrado"})

        def do_POST(self):
            path = self.path.split("?")[0]
            data, err = self._body()
            if err:
                self._send(400, {"error": err})
                return
            iid = identity["instance_id"]

            if path == "/api/load":
                if data.get("confirm") != "CARGA":
                    self._send(400, {"error": 'falta confirm = "CARGA"'})
                    return
                try:
                    seconds = int(data.get("seconds"))
                    workers = int(data.get("workers"))
                except (TypeError, ValueError):
                    self._send(400, {"error": "seconds y workers deben ser enteros"})
                    return
                if not 5 <= seconds <= cfg["max_load_seconds"]:
                    self._send(400, {"error": f"seconds fuera de rango 5..{cfg['max_load_seconds']}"})
                    return
                if not 1 <= workers <= cfg["max_workers"]:
                    self._send(400, {"error": f"workers fuera de rango 1..{cfg['max_workers']}"})
                    return
                if read_fault() is not None:
                    self._send(409, {"error": "instancia con falla activa; no se inicia carga"})
                    return
                info, err = loads.start(seconds, workers, iid)
                if err:
                    self._send(409, {"error": err, "instance_id": iid})
                    return
                log("load_started", instance_id=iid, **info)
                self._send(202, {"instance_id": iid, "load": info})

            elif path == "/api/stop":
                stopped, info = loads.stop()
                self._send(200, {"instance_id": iid, "stopped": stopped, "load": info})

            elif path == "/api/fault":
                expected = f"FALLA {iid}"
                if data.get("confirm") != expected:
                    log("fault_rejected", instance_id=iid, received=str(data.get("confirm"))[:40])
                    self._send(409, {
                        "error": "confirmación no coincide con la instancia que recibió la petición; no se inyectó falla",
                        "instance_id": iid,
                        "expected": expected,
                    })
                    return
                if read_fault() is not None:
                    self._send(409, {"error": "la falla ya está activa", "instance_id": iid})
                    return
                marker = {"injected_utc": utc_now(), "instance_id": iid}
                tmp = FAULT_MARKER + ".tmp"
                with open(tmp, "w", encoding="utf-8") as fh:
                    json.dump(marker, fh)
                    fh.flush()
                    os.fsync(fh.fileno())
                os.replace(tmp, FAULT_MARKER)
                loads.stop()
                log("fault_injected", **marker)
                self._send(200, {"fault": marker, "note": "/health y /api/check devolverán 503"})

            else:
                self._send(404, {"error": "no encontrado"})

    return Handler


def main():
    with open(CONFIG_PATH, encoding="utf-8") as fh:
        cfg = json.load(fh)
    os.makedirs(STATE_DIR, exist_ok=True)
    identity = imds_identity()
    loads = LoadManager(int(cfg["max_load_seconds"]), int(cfg["max_workers"]))
    server = ThreadingHTTPServer(("0.0.0.0", PORT), make_handler(cfg, identity, loads))
    server.daemon_threads = True
    log("started", port=PORT, fault_present=read_fault() is not None, **identity,
        app_version=cfg["app_version"], build=cfg["build"])
    server.serve_forever()


if __name__ == "__main__":
    main()
