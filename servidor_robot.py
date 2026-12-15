#!/usr/bin/env python3
"""Servidor del robot UFactory Lite 6 en la Raspberry (proyecto Tangram).

MATLAB (en la laptop, red RED_Tangram) hace la visión y manda comandos por HTTP; este
servidor los ejecuta con el SDK de xArm (prueba_movimiento.PruebaLite6) por Ethernet.

Todas las peticiones llevan el encabezado  X-Token: <token>  (ver --token).
    GET  /estado        conexión, posición, si se mueve, código de error, tarea actual
    POST /inicializar   conecta (si hace falta), limpia errores, habilita motores
    POST /mover         {"x","y","z","roll","pitch","yaw","vel","esperar":true}
    POST /pinza         {"accion": "abrir" | "cerrar" | "detener", "espera_s": 1.0}
    POST /pick_place    secuencia completa de una pieza (ver pick_place abajo)
    POST /stop          detiene el robot YA (cancela la tarea en curso)
    POST /desconectar

La secuencia de cada pieza se ejecuta COMPLETA aquí: si el Wi-Fi falla a la mitad, el
robot no se queda detenido con la pieza en el aire. /stop siempre la interrumpe.
Los límites de seguridad se revisan aquí también (aunque MATLAB ya los revise).

Uso:
    python3 servidor_robot.py --ip-robot 192.168.1.185
    python3 servidor_robot.py --simulado          # sin robot, para probar la red y MATLAB
"""
import argparse
import json
import math
import threading
import time
import traceback
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Cancelado(Exception):
    pass


class RobotSimulado:
    """Mismos métodos que PruebaLite6, sin robot: se mueve en línea recta a 'vel' mm/s."""

    def __init__(self, ip_robot="simulado"):
        self.pos = [150.0, 0.0, 200.0, 180.0, 0.0, 0.0]
        self.destino = list(self.pos)
        self.t0 = time.time()
        self.dur = 0.0
        self.origen = list(self.pos)

    def _actualizar(self):
        if self.dur <= 0:
            return
        a = min(1.0, (time.time() - self.t0) / self.dur)
        self.pos = [o + a * (d - o) for o, d in zip(self.origen, self.destino)]
        if a >= 1.0:
            self.dur = 0.0

    def inicializar(self):
        return True

    def mover_a(self, x, y, z, roll=180.0, pitch=0.0, yaw=0.0, velocidad=80):
        self._actualizar()
        self.origen = list(self.pos)
        self.destino = [float(x), float(y), float(z), float(roll), float(pitch), float(yaw)]
        dist = math.dist(self.origen[:3], self.destino[:3])
        self.dur = max(0.05, dist / max(float(velocidad), 1.0) / 10.0)  # 10x más rápido
        self.t0 = time.time()
        return 0

    def esta_moviendo(self):
        self._actualizar()
        return self.dur > 0

    def codigo_error(self):
        return 0

    def posicion(self):
        self._actualizar()
        return list(self.pos)

    def abrir_pinza(self, espera_s=1.0):
        time.sleep(min(float(espera_s), 0.2))
        return 0

    def cerrar_pinza(self, espera_s=1.0):
        time.sleep(min(float(espera_s), 0.2))
        return 0

    def detener_pinza(self):
        return 0

    def stop(self):
        self._actualizar()
        self.destino = list(self.pos)
        self.dur = 0.0
        return True

    def desconectar(self):
        pass


class Controlador:
    def __init__(self, args):
        self.args = args
        self.robot = None
        self.candado = threading.Lock()      # una tarea de movimiento a la vez
        self.cancelar = threading.Event()
        self.tarea = "libre"
        self.ultimo_error = ""

    # --- conexión ---
    def conectar(self):
        if self.robot is not None:
            return
        if self.args.simulado:
            self.robot = RobotSimulado()
        else:
            from prueba_movimiento import PruebaLite6   # SDK de xArm
            self.robot = PruebaLite6(self.args.ip_robot)
        print(f"Robot conectado ({'simulado' if self.args.simulado else self.args.ip_robot})", flush=True)

    def inicializar(self):
        self.conectar()
        self.cancelar.clear()
        self.robot.inicializar()

    # --- seguridad ---
    def revisar_limites(self, x, y, z):
        a = self.args
        if not (a.x_min <= x <= a.x_max and a.y_min <= y <= a.y_max and a.z_min <= z <= a.z_max):
            raise ValueError(f"({x:.1f}, {y:.1f}, {z:.1f}) fuera de los límites "
                             f"X[{a.x_min},{a.x_max}] Y[{a.y_min},{a.y_max}] Z[{a.z_min},{a.z_max}]")
        if math.hypot(x, y) > a.radio_max:
            raise ValueError(f"({x:.1f}, {y:.1f}) fuera del alcance seguro ({a.radio_max} mm)")

    # --- movimiento ---
    def mover(self, x, y, z, roll, pitch, yaw, vel, esperar=True, revisar=True):
        if self.cancelar.is_set():
            raise Cancelado("tarea cancelada con /stop")
        if revisar:
            self.revisar_limites(x, y, z)
        codigo = self.robot.mover_a(x, y, z, roll, pitch, yaw, vel)
        if codigo not in (0, None):
            raise RuntimeError(f"set_position devolvió el código {codigo} hacia ({x:.1f}, {y:.1f}, {z:.1f})")
        if esperar:
            self.esperar_llegada([x, y, z])

    def esperar_llegada(self, xyz):
        t0 = time.time()
        time.sleep(0.1)
        while True:
            if self.cancelar.is_set():
                self.robot.stop()
                raise Cancelado("tarea cancelada con /stop")
            err = self.robot.codigo_error()
            if err:
                raise RuntimeError(f"el robot reporta el error {err}")
            p = self.robot.posicion()
            if not self.robot.esta_moviendo() and math.dist(p[:3], xyz) < self.args.tol_llegada:
                return
            if time.time() - t0 > self.args.timeout:
                raise TimeoutError(f"no llegó a ({xyz[0]:.1f}, {xyz[1]:.1f}, {xyz[2]:.1f}) en {self.args.timeout} s")
            time.sleep(0.05)

    def pinza(self, accion, espera_s=1.0):
        if accion == "abrir":
            self.robot.abrir_pinza(espera_s)
        elif accion == "cerrar":
            self.robot.cerrar_pinza(espera_s)
        elif accion == "detener":
            self.robot.detener_pinza()
        else:
            raise ValueError(f"acción de pinza desconocida: {accion}")

    def pick_place(self, d):
        """arriba del agarre -> BAJAR -> cerrar -> SUBIR -> arriba del destino (ya girada)
        -> BAJAR -> abrir -> SUBIR. Las bajadas y subidas solo cambian Z."""
        ax, ay = d["agarre"]
        sx, sy = d["soltar"]
        zs, za, zp = d["z_segura"], d["z_agarre"], d["z_soltar"]
        oa, os_ = d["orient_agarre"], d["orient_soltar"]
        vt, vv = d.get("vel_traslado", 80), d.get("vel_vertical", 20)
        ep = d.get("espera_pinza", 1.0)
        for x, y, z in ((ax, ay, zs), (ax, ay, za), (sx, sy, zs), (sx, sy, zp)):
            self.revisar_limites(x, y, z)          # todo se revisa ANTES de mover
        pasos = [
            ("arriba del agarre", lambda: self.mover(ax, ay, zs, *oa, vt)),
            ("bajar a tomar", lambda: self.mover(ax, ay, za, *oa, vv)),
            ("cerrar pinza", lambda: self.pinza("cerrar", ep)),
            ("subir", lambda: self.mover(ax, ay, zs, *oa, vv)),
            ("arriba del destino", lambda: self.mover(sx, sy, zs, *os_, vt)),
            ("bajar a soltar", lambda: self.mover(sx, sy, zp, *os_, vv)),
            ("abrir pinza", lambda: self.pinza("abrir", ep)),
            ("subir", lambda: self.mover(sx, sy, zs, *os_, vv)),
        ]
        hechos = []
        for nombre, paso in pasos:
            self.tarea = f"pick_place: {nombre}"
            paso()
            hechos.append(nombre)
        return hechos

    def estado(self):
        e = {"conectado": self.robot is not None, "simulado": self.args.simulado,
             "tarea": self.tarea, "ultimo_error": self.ultimo_error}
        if self.robot is not None:
            try:
                e.update(posicion=self.robot.posicion(), moviendo=bool(self.robot.esta_moviendo()),
                         codigo_error=int(self.robot.codigo_error()))
            except Exception as ex:  # noqa: BLE001
                e["error_lectura"] = str(ex)
        return e

    def stop(self):
        self.cancelar.set()
        if self.robot is not None:
            self.robot.stop()


def crear_handler(ctl, token):
    class Handler(BaseHTTPRequestHandler):
        def _responder(self, codigo, datos):
            cuerpo = json.dumps(datos).encode()
            self.send_response(codigo)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(cuerpo)))
            self.end_headers()
            self.wfile.write(cuerpo)

        def _autorizado(self):
            if token and self.headers.get("X-Token") != token:
                self._responder(401, {"ok": False, "error": "token incorrecto"})
                return False
            return True

        def do_GET(self):
            if not self._autorizado():
                return
            if self.path.split("?")[0] == "/estado":
                self._responder(200, {"ok": True, **ctl.estado()})
            else:
                self._responder(404, {"ok": False, "error": "no existe"})

        def do_POST(self):
            if not self._autorizado():
                return
            ruta = self.path.split("?")[0]
            try:
                n = int(self.headers.get("Content-Length", 0))
                d = json.loads(self.rfile.read(n) or b"{}")
            except ValueError:
                self._responder(200, {"ok": False, "error": "JSON inválido"})
                return

            if ruta == "/stop":                       # sin candado: siempre responde
                ctl.stop()
                self._responder(200, {"ok": True, "mensaje": "robot detenido"})
                return

            if not ctl.candado.acquire(blocking=False):
                self._responder(200, {"ok": False, "error": f"robot ocupado ({ctl.tarea})"})
                return
            try:
                if ruta == "/inicializar":
                    ctl.inicializar()
                    r = {}
                elif ruta == "/mover":
                    ctl.conectar()
                    ctl.tarea = "mover"
                    ctl.mover(float(d["x"]), float(d["y"]), float(d["z"]),
                              float(d.get("roll", 180)), float(d.get("pitch", 0)),
                              float(d.get("yaw", 0)), float(d.get("vel", 80)),
                              bool(d.get("esperar", True)), not bool(d.get("pose_fija", False)))
                    r = {"posicion": ctl.robot.posicion()}
                elif ruta == "/pinza":
                    ctl.conectar()
                    ctl.pinza(d.get("accion", ""), float(d.get("espera_s", 1.0)))
                    r = {}
                elif ruta == "/pick_place":
                    ctl.conectar()
                    r = {"pasos": ctl.pick_place(d), "posicion": ctl.robot.posicion()}
                elif ruta == "/desconectar":
                    if ctl.robot is not None:
                        ctl.robot.desconectar()
                        ctl.robot = None
                    r = {}
                else:
                    self._responder(404, {"ok": False, "error": "no existe"})
                    return
                ctl.ultimo_error = ""
                self._responder(200, {"ok": True, **r})
            except (ValueError, KeyError) as e:
                ctl.ultimo_error = str(e)
                self._responder(200, {"ok": False, "error": str(e)})
            except Cancelado as e:
                ctl.ultimo_error = str(e)
                self._responder(200, {"ok": False, "error": str(e)})
            except Exception as e:  # noqa: BLE001
                ctl.ultimo_error = str(e)
                traceback.print_exc()
                try:
                    ctl.robot.stop()
                except Exception:  # noqa: BLE001
                    pass
                self._responder(200, {"ok": False, "error": str(e)})
            finally:
                ctl.tarea = "libre"
                ctl.candado.release()

        def log_message(self, fmt, *args):
            print("%s %s" % (self.address_string(), fmt % args), flush=True)

    return Handler


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--puerto", type=int, default=8081)
    ap.add_argument("--ip-robot", default="192.168.1.185")
    ap.add_argument("--token", default="tangram2026")
    ap.add_argument("--simulado", action="store_true", help="sin robot (pruebas)")
    ap.add_argument("--timeout", type=float, default=30.0, help="s por movimiento")
    ap.add_argument("--tol-llegada", type=float, default=1.5, help="mm")
    ap.add_argument("--x-min", type=float, default=100);  ap.add_argument("--x-max", type=float, default=400)
    ap.add_argument("--y-min", type=float, default=-300); ap.add_argument("--y-max", type=float, default=300)
    ap.add_argument("--z-min", type=float, default=60);   ap.add_argument("--z-max", type=float, default=300)
    ap.add_argument("--radio-max", type=float, default=430)
    a = ap.parse_args()

    ctl = Controlador(a)
    srv = ThreadingHTTPServer(("0.0.0.0", a.puerto), crear_handler(ctl, a.token))
    print(f"Servidor del robot en el puerto {a.puerto} "
          f"({'SIMULADO' if a.simulado else 'robot ' + a.ip_robot})", flush=True)
    try:
        srv.serve_forever()
    finally:
        ctl.stop()


if __name__ == "__main__":
    main()
