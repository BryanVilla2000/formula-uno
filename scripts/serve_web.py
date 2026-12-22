#!/usr/bin/env python3
"""Sirve la versión web de la app para abrirla desde un teléfono (Safari, Chrome).

    cd mobile && flutter build web --release --no-web-resources-cdn && cd ..
    ./scripts/serve_web.py [puerto] [URL de la API]

Las rutas de la API se reenvían al backend. Así el navegador lo ve todo en la
misma dirección y la API no necesita permitir peticiones de otros orígenes (CORS).
Si la API está apagada la app se ve igual; solo falla "Sincronizar".
"""
import functools
import http.server
import json
import pathlib
import socket
import sys
import urllib.error
import urllib.request

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8090
API = (sys.argv[2] if len(sys.argv) > 2 else "http://localhost:8080").rstrip("/")
WEB = pathlib.Path(__file__).resolve().parent.parent / "mobile" / "build" / "web"
API_PATHS = {"/health", "/laps", "/sync/batch", "/leaderboard"}


class Handler(http.server.SimpleHTTPRequestHandler):
    def is_api(self):
        return self.path.split("?")[0] in API_PATHS

    def do_GET(self):
        if self.is_api():
            self.forward()
        else:
            super().do_GET()

    def do_POST(self):
        if self.is_api():
            self.forward()
        else:
            self.send_error(404)

    def forward(self):
        length = int(self.headers.get("Content-Length") or 0)
        request = urllib.request.Request(
            API + self.path,
            data=self.rfile.read(length) if self.command == "POST" else None,
            headers={"Content-Type": self.headers.get("Content-Type", "application/json")},
            method=self.command,
        )
        try:
            with urllib.request.urlopen(request, timeout=8) as response:
                self.reply(response.status, response.headers.get("Content-Type"), response.read())
        except urllib.error.HTTPError as err:  # 4xx y 5xx de la API: se devuelven tal cual
            self.reply(err.code, err.headers.get("Content-Type"), err.read())
        except OSError:
            body = {"error": {"code": "api_unavailable", "message": "la API está apagada."}}
            self.reply(502, "application/json", json.dumps(body).encode())

    def reply(self, status, content_type, body):
        self.send_response(status)
        self.send_header("Content-Type", content_type or "application/octet-stream")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def end_headers(self):
        # Para que el teléfono no se quede con una versión anterior de la app.
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()


def lan_ip():
    """IP de este equipo en la red local. Un socket UDP no envía nada al conectar."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        try:
            s.connect(("10.255.255.255", 1))
            return s.getsockname()[0]
        except OSError:
            return "localhost"


if __name__ == "__main__":
    if not (WEB / "index.html").exists():
        sys.exit("Falta compilar: cd mobile && flutter build web --release --no-web-resources-cdn")
    server = http.server.ThreadingHTTPServer(
        ("0.0.0.0", PORT), functools.partial(Handler, directory=str(WEB)))
    print(f"Abre en el teléfono (misma wifi): http://{lan_ip()}:{PORT}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
