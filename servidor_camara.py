#!/usr/bin/env python3
"""Servidor de fotos de la webcam C170 en la Raspberry (proyecto Tangram).

MATLAB (o cualquier navegador conectado a RED_Tangram) pide una foto nueva por HTTP:
    http://192.168.50.1:8080/foto.png   foto sin pérdida (la que usa MATLAB)
    http://192.168.50.1:8080/foto.jpg   foto comprimida (para ver rápido)
    http://192.168.50.1:8080/estado     JSON con resolución, controles y hora del último cuadro
    http://192.168.50.1:8080/           página de prueba

La cámara se mantiene abierta y un hilo lee cuadros continuamente: cada foto que se
pide es un cuadro tomado DESPUÉS de la petición (no uno viejo del búfer).
Exposición y balance de blancos manuales con v4l2-ctl, mismos valores que en MATLAB
(abrirCamara.m): exposición -8 en Windows = 2^-8 s = 39 unidades de 100 us.

Uso:
    python3 servidor_camara.py                      # servidor en el puerto 8080
    python3 servidor_camara.py --una-foto foto.png  # solo toma una foto y sale
"""
import argparse
import glob
import json
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import cv2


def buscar_dispositivo(pedido):
    if pedido != "auto":
        return pedido
    c170 = sorted(glob.glob("/dev/v4l/by-id/*C170*video-index0"))
    return c170[0] if c170 else "/dev/video0"


def v4l2(dispositivo, *args):
    r = subprocess.run(["v4l2-ctl", "-d", dispositivo, *args],
                       capture_output=True, text=True, timeout=5)
    return r.stdout + r.stderr


def fijar_controles(dispositivo, exposicion, balance):
    """Apaga los automáticos y fija los valores (los nombres cambian según el kernel)."""
    ctrls = v4l2(dispositivo, "--list-ctrls")
    if "exposure_time_absolute" in ctrls:
        cmds = ["auto_exposure=1", f"exposure_time_absolute={exposicion}",
                "white_balance_automatic=0", f"white_balance_temperature={balance}"]
        leer = "auto_exposure,exposure_time_absolute,white_balance_automatic,white_balance_temperature"
    else:
        cmds = ["exposure_auto=1", f"exposure_absolute={exposicion}",
                "white_balance_temperature_auto=0", f"white_balance_temperature={balance}"]
        leer = "exposure_auto,exposure_absolute,white_balance_temperature_auto,white_balance_temperature"
    for c in cmds:
        salida = v4l2(dispositivo, "-c", c).strip()
        if salida:
            print(f"Aviso v4l2 ({c}): {salida}", flush=True)
    return v4l2(dispositivo, f"--get-ctrl={leer}")


class Camara:
    def __init__(self, dispositivo, ancho, alto, exposicion, balance):
        self.dispositivo = dispositivo
        self.exposicion = exposicion
        self.balance = balance
        self.cap = cv2.VideoCapture(dispositivo, cv2.CAP_V4L2)
        if not self.cap.isOpened():
            raise RuntimeError(f"No se pudo abrir la cámara {dispositivo}")
        self.cap.set(cv2.CAP_PROP_FRAME_WIDTH, ancho)
        self.cap.set(cv2.CAP_PROP_FRAME_HEIGHT, alto)
        self.cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
        self.cap.read()                      # arranca la captura antes de fijar controles
        self.controles = fijar_controles(dispositivo, exposicion, balance)
        print("Controles de la cámara:\n" + self.controles, flush=True)
        self.cuadro = None
        self.t_cuadro = 0.0
        self.cond = threading.Condition()
        self.activo = True
        threading.Thread(target=self._leer, daemon=True).start()

    def _leer(self):
        fallas = 0
        while self.activo:
            ok, img = self.cap.read()
            if not ok:
                fallas += 1
                time.sleep(0.05)
                if fallas > 100:   # ~5 s sin cuadros: salir y que systemd reinicie
                    print("La cámara dejó de responder.", flush=True)
                    self.activo = False
                    sys.exit(1)
                continue
            fallas = 0
            with self.cond:
                self.cuadro = img
                self.t_cuadro = time.time()
                self.cond.notify_all()

    def foto(self, timeout=3.0):
        """Primer cuadro capturado después de la petición (+50 ms de margen)."""
        t_pedido = time.time() + 0.05
        with self.cond:
            ok = self.cond.wait_for(lambda: self.t_cuadro > t_pedido, timeout)
            if not ok:
                raise RuntimeError("Tiempo agotado esperando un cuadro de la cámara")
            return self.cuadro.copy(), self.t_cuadro


def crear_handler(cam):
    class Handler(BaseHTTPRequestHandler):
        def _enviar(self, codigo, tipo, datos):
            self.send_response(codigo)
            self.send_header("Content-Type", tipo)
            self.send_header("Content-Length", str(len(datos)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(datos)

        def do_GET(self):
            ruta = self.path.split("?")[0]
            try:
                if ruta in ("/foto.png", "/foto.jpg"):
                    img, t = cam.foto()
                    ext = ".png" if ruta.endswith("png") else ".jpg"
                    params = [cv2.IMWRITE_JPEG_QUALITY, 95] if ext == ".jpg" else []
                    ok, buf = cv2.imencode(ext, img, params)
                    tipo = "image/png" if ext == ".png" else "image/jpeg"
                    self._enviar(200, tipo, buf.tobytes())
                elif ruta == "/estado":
                    h, w = (cam.cuadro.shape[:2] if cam.cuadro is not None else (0, 0))
                    datos = {"dispositivo": cam.dispositivo, "ancho": w, "alto": h,
                             "ultimo_cuadro": cam.t_cuadro, "ahora": time.time(),
                             "exposicion_100us": cam.exposicion, "balance_K": cam.balance,
                             "controles": cam.controles}
                    self._enviar(200, "application/json", json.dumps(datos, indent=1).encode())
                elif ruta == "/":
                    html = ("<html><body style='font-family:sans-serif'><h3>Cámara Tangram</h3>"
                            "<img src='/foto.jpg' width='640'><p><a href='/estado'>estado</a></p>"
                            "</body></html>")
                    self._enviar(200, "text/html; charset=utf-8", html.encode())
                else:
                    self._enviar(404, "text/plain", b"no existe")
            except Exception as e:  # noqa: BLE001 - se informa al cliente
                self._enviar(500, "text/plain; charset=utf-8", str(e).encode())

        def log_message(self, fmt, *args):
            print("%s %s" % (self.address_string(), fmt % args), flush=True)

    return Handler


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--puerto", type=int, default=8080)
    ap.add_argument("--dispositivo", default="auto", help="auto = busca la C170")
    ap.add_argument("--ancho", type=int, default=640)   # debe coincidir con camaraPara2.mat
    ap.add_argument("--alto", type=int, default=480)
    ap.add_argument("--exposicion", type=int, default=39, help="unidades de 100 us")
    ap.add_argument("--balance", type=int, default=6500, help="K")
    ap.add_argument("--calentamiento", type=float, default=3.0, help="s antes de servir")
    ap.add_argument("--una-foto", metavar="ARCHIVO", help="toma una foto, la guarda y sale")
    a = ap.parse_args()

    disp = buscar_dispositivo(a.dispositivo)
    cam = Camara(disp, a.ancho, a.alto, a.exposicion, a.balance)
    time.sleep(a.calentamiento)   # la cámara tarda en aplicar exposición y balance

    if a.una_foto:
        img, _ = cam.foto()
        cv2.imwrite(a.una_foto, img)
        print(f"Foto guardada en {a.una_foto} ({img.shape[1]}x{img.shape[0]})")
        cam.activo = False
        return

    srv = ThreadingHTTPServer(("0.0.0.0", a.puerto), crear_handler(cam))
    print(f"Servidor de fotos en el puerto {a.puerto} (cámara {disp})", flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
