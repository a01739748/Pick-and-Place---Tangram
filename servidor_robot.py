#!/usr/bin/env python3
# Servidor y CLI del Lite 6: corre pick_place completo acá, frena con /stop y soporta modo simulado
import argparse
import json
import math
import os
import sys
import threading
import time
import traceback
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DEFAULT_IP_ROBOT = os.environ.get("TANGRAM_IP_ROBOT", "192.168.1.185")
DEFAULT_TOKEN = os.environ.get("TANGRAM_TOKEN", "tangram2026")


class Cancelado(Exception):
    pass


class Lite6Driver:
    def __init__(self, ip_robot=DEFAULT_IP_ROBOT):
        from xarm.wrapper import XArmAPI
        self.arm = XArmAPI(ip_robot, is_radian=False)
        self.home = [198.0, 2.5, 116.6, 180.0, -10.0, 0.0]

    def inicializar(self):
        self.arm.clean_error()
        self.arm.clean_warn()
        self.arm.motion_enable(enable=True)
        self.arm.set_mode(0)
        self.arm.set_state(0)
        time.sleep(0.5)
        return True

    def stop(self):
        self.arm.set_state(4)
        return True

    def mover_a(self, x, y, z, roll=180.0, pitch=0.0, yaw=0.0, velocidad=80):
        x, y, z = float(x), float(y), float(z)
        if math.hypot(x, y) > 430.0:
            raise ValueError(f"Coordenada fuera de alcance seguro: X={x}, Y={y}")
        self.arm.set_state(0)
        return self.arm.set_position(
            x=x, y=y, z=z, roll=float(roll), pitch=float(pitch), yaw=float(yaw),
            speed=float(velocidad), mvacc=800, wait=False
        )

    def mover_tool(self, dx=0.0, dy=0.0, dz=0.0, velocidad=20):
        self.arm.set_state(0)
        return self.arm.set_tool_position(
            x=float(dx), y=float(dy), z=float(dz),
            speed=float(velocidad), mvacc=800, wait=False
        )

    def esta_moviendo(self):
        return bool(self.arm.get_is_moving())

    def codigo_error(self):
        return int(self.arm.error_code)

    def posicion(self):
        code, pos = self.arm.get_position()
        if code != 0:
            raise RuntimeError(f"get_position falló con código {code}")
        return [float(v) for v in pos]

    # La pinza no avisa al terminar, así que esperamos un ratito
    def abrir_pinza(self, espera_s=1.0):
        code = self.arm.open_lite6_gripper()
        time.sleep(float(espera_s))
        return code

    def cerrar_pinza(self, espera_s=1.0):
        code = self.arm.close_lite6_gripper()
        time.sleep(float(espera_s))
        return code

    def detener_pinza(self):
        return self.arm.stop_lite6_gripper()

    def desconectar(self):
        try:
            self.arm.set_state(4)
            self.arm.disconnect()
        except Exception:
            pass


# Simula el robot para probar flujos sin necesitar el brazo conectado
class RobotSimulado:
    def __init__(self):
        self.pos = [150.0, 0.0, 200.0, 180.0, 0.0, 0.0]
        self.origen = list(self.pos)
        self.destino = list(self.pos)
        self.t0 = time.time()
        self.dur = 0.0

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
        self.dur = max(0.05, dist / max(float(velocidad), 1.0) / 10.0)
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
        self.candado = threading.Lock()
        self.cancelar = threading.Event()
        self.tarea = "libre"
        self.ultimo_error = ""

    def conectar(self):
        if self.robot is not None:
            return
        self.robot = RobotSimulado() if self.args.simulado else Lite6Driver(self.args.ip_robot)
        print(f"Robot conectado ({'simulado' if self.args.simulado else self.args.ip_robot})", flush=True)

    def inicializar(self):
        self.conectar()
        self.cancelar.clear()
        self.robot.inicializar()

    def revisar_limites(self, x, y, z):
        a = self.args
        if not (a.x_min <= x <= a.x_max and a.y_min <= y <= a.y_max and a.z_min <= z <= a.z_max):
            raise ValueError(f"({x:.1f}, {y:.1f}, {z:.1f}) fuera de límites "
                             f"X[{a.x_min},{a.x_max}] Y[{a.y_min},{a.y_max}] Z[{a.z_min},{a.z_max}]")
        if math.hypot(x, y) > a.radio_max:
            raise ValueError(f"({x:.1f}, {y:.1f}) fuera del alcance seguro ({a.radio_max} mm)")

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

    # Hace toda la secuencia acá para que no se quede a medias si se corta el Wi-Fi
    def pick_place(self, d):
        ax, ay = d["agarre"]
        sx, sy = d["soltar"]
        zs, za, zp = d["z_segura"], d["z_agarre"], d["z_soltar"]
        oa, os_ = d["orient_agarre"], d["orient_soltar"]
        vt, vv = d.get("vel_traslado", 80), d.get("vel_vertical", 20)
        ep = d.get("espera_pinza", 1.0)
        for x, y, z in ((ax, ay, zs), (ax, ay, za), (sx, sy, zs), (sx, sy, zp)):
            self.revisar_limites(x, y, z)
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
            except Exception as ex:
                e["error_lectura"] = str(ex)
        return e

    def stop(self):
        self.cancelar.set()
        if self.robot is not None:
            self.robot.stop()


def ejecutar_servidor(args):
    ctl = Controlador(args)

    class Handler(BaseHTTPRequestHandler):
        def _responder(self, codigo, datos):
            cuerpo = json.dumps(datos).encode()
            self.send_response(codigo)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(cuerpo)))
            self.end_headers()
            self.wfile.write(cuerpo)

        def _autorizado(self):
            if args.token and self.headers.get("X-Token") != args.token:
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

            # /stop pasa sin candado para frenar de inmediato
            if ruta == "/stop":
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
            except (ValueError, KeyError, Cancelado) as e:
                ctl.ultimo_error = str(e)
                self._responder(200, {"ok": False, "error": str(e)})
            except Exception as e:
                ctl.ultimo_error = str(e)
                traceback.print_exc()
                try:
                    if ctl.robot is not None:
                        ctl.robot.stop()
                except Exception:
                    pass
                self._responder(200, {"ok": False, "error": str(e)})
            finally:
                ctl.tarea = "libre"
                ctl.candado.release()

        def log_message(self, fmt, *args):
            print("%s %s" % (self.address_string(), fmt % args), flush=True)

    srv = ThreadingHTTPServer(("0.0.0.0", args.puerto), Handler)
    print(f"Servidor del robot en el puerto {args.puerto} "
          f"({'SIMULADO' if args.simulado else 'robot ' + args.ip_robot})", flush=True)
    try:
        srv.serve_forever()
    finally:
        ctl.stop()


def leer_token(ruta_token="/opt/tangram/token"):
    try:
        return open(ruta_token).read().strip()
    except OSError:
        return DEFAULT_TOKEN


def ejecutar_cli(args):
    v = args.valores
    c = args.cmd
    tok = args.token or leer_token()
    if c == "crudo":
        metodo, ruta = v[0].upper(), v[1]
        datos = None if metodo == "GET" else json.loads(sys.stdin.read() or "{}")
    elif c == "estado":
        metodo, ruta, datos = "GET", "/estado", None
    elif c in ("inicializar", "stop", "desconectar"):
        metodo, ruta, datos = "POST", "/" + c, {}
    elif c == "mover":
        x, y, z = map(float, v[:3])
        roll, pitch, yaw = (list(map(float, v[3:6])) + [180, 0, 0][len(v[3:6]):])
        metodo, ruta = "POST", "/mover"
        datos = {"x": x, "y": y, "z": z, "roll": roll, "pitch": pitch, "yaw": yaw,
                 "vel": args.vel, "esperar": True}
    elif c == "pinza":
        metodo, ruta = "POST", "/pinza"
        datos = {"accion": v[0], "espera_s": 1.0}
    elif c == "pick":
        ax, ay, sx, sy = map(float, v[:4])
        metodo, ruta = "POST", "/pick_place"
        datos = {"agarre": [ax, ay], "soltar": [sx, sy], "z_segura": args.z_segura,
                 "z_agarre": args.z_agarre, "z_soltar": args.z_soltar,
                 "orient_agarre": [180, 0, 0], "orient_soltar": [180, 0, args.yaw_soltar],
                 "vel_traslado": args.vel, "vel_vertical": 20, "espera_pinza": 1.0}
    else:
        raise SystemExit(f"Comando desconocido: {c}")

    try:
        req = urllib.request.Request(
            args.url + ruta, method=metodo,
            data=None if datos is None else json.dumps(datos).encode(),
            headers={"X-Token": tok, "Content-Type": "application/json"}
        )
        with urllib.request.urlopen(req, timeout=180) as r:
            res = json.loads(r.read())
    except Exception as e:
        res = {"ok": False, "error": f"servidor del robot no responde: {e}"}
    print(json.dumps(res, ensure_ascii=False))
    sys.exit(0 if res.get("ok") else 1)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="modo")

    srv_p = sub.add_parser("servir")
    srv_p.add_argument("--puerto", type=int, default=8081)
    srv_p.add_argument("--ip-robot", default=DEFAULT_IP_ROBOT)
    srv_p.add_argument("--token", default=DEFAULT_TOKEN)
    srv_p.add_argument("--simulado", action="store_true")
    srv_p.add_argument("--timeout", type=float, default=30.0)
    srv_p.add_argument("--tol-llegada", type=float, default=1.5)
    srv_p.add_argument("--x-min", type=float, default=100);  srv_p.add_argument("--x-max", type=float, default=400)
    srv_p.add_argument("--y-min", type=float, default=-300); srv_p.add_argument("--y-max", type=float, default=300)
    srv_p.add_argument("--z-min", type=float, default=60);   srv_p.add_argument("--z-max", type=float, default=300)
    srv_p.add_argument("--radio-max", type=float, default=430)

    cli_p = sub.add_parser("cli")
    cli_p.add_argument("cmd")
    cli_p.add_argument("valores", nargs="*")
    cli_p.add_argument("--url", default="http://127.0.0.1:8081")
    cli_p.add_argument("--token", default="")
    cli_p.add_argument("--vel", type=float, default=50)
    cli_p.add_argument("--yaw-soltar", type=float, default=0)
    cli_p.add_argument("--z-segura", type=float, default=200)
    cli_p.add_argument("--z-agarre", type=float, default=86)
    cli_p.add_argument("--z-soltar", type=float, default=90)

    args, extras = ap.parse_known_args()
    # Si se llama directo con un comando tipo "estado" o "mover", asumimos CLI
    if args.modo is None:
        cli_args = cli_p.parse_args(extras or sys.argv[1:])
        ejecutar_cli(cli_args)
    elif args.modo == "servir":
        ejecutar_servidor(args)
    elif args.modo == "cli":
        ejecutar_cli(args)


if __name__ == "__main__":
    main()
