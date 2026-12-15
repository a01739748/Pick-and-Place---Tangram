#!/usr/bin/env python3
"""Servidor y CLI unificados para UFactory Lite 6 y cámara en Raspberry Pi."""
import argparse, glob, json, math, os, subprocess, sys, threading, time, traceback, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DEFAULT_IP_ROBOT = os.environ.get("TANGRAM_IP_ROBOT", "192.168.1.177")
DEFAULT_TOKEN = os.environ.get("TANGRAM_TOKEN", "tangram2026")


class Lite6Driver:
    def __init__(self, ip_robot=DEFAULT_IP_ROBOT):
        from xarm.wrapper import XArmAPI
        self.arm = XArmAPI(ip_robot, is_radian=False)

    def inicializar(self):
        self.arm.clean_error()
        self.arm.clean_warn()
        self.arm.motion_enable(enable=True)
        self.arm.set_mode(0)
        self.arm.set_state(0)
        time.sleep(0.5)

    def mover_a(self, x, y, z, roll=180.0, pitch=0.0, yaw=0.0, velocidad=80):
        self.arm.set_state(0)
        return self.arm.set_position(
            x=float(x), y=float(y), z=float(z),
            roll=float(roll), pitch=float(pitch), yaw=float(yaw),
            speed=float(velocidad), mvacc=800, wait=False
        )

    def esta_moviendo(self): return bool(self.arm.get_is_moving())
    def codigo_error(self): return int(self.arm.error_code)

    def posicion(self):
        code, pos = self.arm.get_position()
        if code != 0:
            raise RuntimeError(f"get_position falló ({code})")
        return [float(v) for v in pos]

    def abrir_pinza(self, espera_s=1.0):
        self.arm.open_lite6_gripper(); time.sleep(float(espera_s))

    def cerrar_pinza(self, espera_s=1.0):
        self.arm.close_lite6_gripper(); time.sleep(float(espera_s))

    def detener_pinza(self): self.arm.stop_lite6_gripper()
    def stop(self): self.arm.set_state(4)

    def desconectar(self):
        try:
            self.arm.set_state(4); self.arm.disconnect()
        except Exception:
            pass


class RobotSimulado:
    def __init__(self):
        self.pos = [150.0, 0.0, 200.0, 180.0, 0.0, 0.0]
        self.origen = list(self.pos); self.destino = list(self.pos)
        self.t0 = time.time(); self.dur = 0.0

    def _act(self):
        if self.dur <= 0: return
        a = min(1.0, (time.time() - self.t0) / self.dur)
        self.pos = [o + a * (d - o) for o, d in zip(self.origen, self.destino)]
        if a >= 1.0: self.dur = 0.0

    def inicializar(self): pass
    def mover_a(self, x, y, z, roll=180.0, pitch=0.0, yaw=0.0, velocidad=80):
        self._act(); self.origen = list(self.pos)
        self.destino = [float(x), float(y), float(z), float(roll), float(pitch), float(yaw)]
        self.dur = max(0.05, math.dist(self.origen[:3], self.destino[:3]) / max(float(velocidad), 1.0) / 10.0)
        self.t0 = time.time(); return 0

    def esta_moviendo(self): self._act(); return self.dur > 0
    def codigo_error(self): return 0
    def posicion(self): self._act(); return list(self.pos)
    def abrir_pinza(self, espera_s=1.0): time.sleep(min(float(espera_s), 0.2))
    def cerrar_pinza(self, espera_s=1.0): time.sleep(min(float(espera_s), 0.2))
    def detener_pinza(self): pass
    def stop(self): self._act(); self.destino = list(self.pos); self.dur = 0.0
    def desconectar(self): pass


class ControladorRobot:
    def __init__(self, args):
        self.args = args
        self.robot = None
        self.candado = threading.Lock()
        self.cancelar = threading.Event()
        self.tarea = "libre"
        self.ultimo_error = ""

    def conectar(self):
        if self.robot is None:
            self.robot = RobotSimulado() if self.args.simulado else Lite6Driver(self.args.ip_robot)

    def revisar_limites(self, x, y, z):
        a = self.args
        if not (a.x_min <= x <= a.x_max and a.y_min <= y <= a.y_max and a.z_min <= z <= a.z_max):
            raise ValueError(f"({x:.1f}, {y:.1f}, {z:.1f}) fuera de límites")
        if math.hypot(x, y) > a.radio_max:
            raise ValueError(f"({x:.1f}, {y:.1f}) fuera de alcance ({a.radio_max} mm)")

    def mover(self, x, y, z, roll, pitch, yaw, vel, esperar=True, revisar=True):
        if self.cancelar.is_set(): raise RuntimeError("Cancelado por /stop")
        if revisar: self.revisar_limites(x, y, z)
        code = self.robot.mover_a(x, y, z, roll, pitch, yaw, vel)
        if code not in (0, None): raise RuntimeError(f"Error set_position: {code}")
        if esperar:
            t0 = time.time(); time.sleep(0.1)
            while True:
                if self.cancelar.is_set(): self.robot.stop(); raise RuntimeError("Cancelado")
                if self.robot.codigo_error(): raise RuntimeError(f"Error robot: {self.robot.codigo_error()}")
                if not self.robot.esta_moviendo() and math.dist(self.robot.posicion()[:3], [x, y, z]) < self.args.tol_llegada:
                    return
                if time.time() - t0 > self.args.timeout: raise TimeoutError("Timeout de movimiento")
                time.sleep(0.05)

    def pick_place(self, d):
        ax, ay = d["agarre"]; sx, sy = d["soltar"]
        zs, za, zp = d["z_segura"], d["z_agarre"], d["z_soltar"]
        oa, os_ = d["orient_agarre"], d["orient_soltar"]
        vt, vv, ep = d.get("vel_traslado", 80), d.get("vel_vertical", 20), d.get("espera_pinza", 1.0)
        for pt in ((ax, ay, zs), (ax, ay, za), (sx, sy, zs), (sx, sy, zp)):
            self.revisar_limites(*pt)
        secuencia = [
            ("arriba_agarre", lambda: self.mover(ax, ay, zs, *oa, vt)),
            ("bajar_agarre", lambda: self.mover(ax, ay, za, *oa, vv)),
            ("cerrar_pinza", lambda: self.robot.cerrar_pinza(ep)),
            ("subir_agarre", lambda: self.mover(ax, ay, zs, *oa, vv)),
            ("arriba_destino", lambda: self.mover(sx, sy, zs, *os_, vt)),
            ("bajar_soltar", lambda: self.mover(sx, sy, zp, *os_, vv)),
            ("abrir_pinza", lambda: self.robot.abrir_pinza(ep)),
            ("subir_destino", lambda: self.mover(sx, sy, zs, *os_, vv)),
        ]
        for nombre, fn in secuencia:
            self.tarea = nombre; fn()
        return [s[0] for s in secuencia]


def ejecutar_servidor_robot(args):
    ctl = ControladorRobot(args)
    class Handler(BaseHTTPRequestHandler):
        def _json(self, code, data):
            raw = json.dumps(data).encode()
            self.send_response(code); self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(raw))); self.end_headers(); self.wfile.write(raw)

        def _auth(self):
            if args.token and self.headers.get("X-Token") != args.token:
                self._json(401, {"ok": False, "error": "token inválido"}); return False
            return True

        def do_GET(self):
            if not self._auth(): return
            if self.path.split("?")[0] == "/estado":
                st = {"ok": True, "conectado": ctl.robot is not None, "simulado": args.simulado, "tarea": ctl.tarea}
                if ctl.robot:
                    st.update(posicion=ctl.robot.posicion(), moviendo=ctl.robot.esta_moviendo(), codigo_error=ctl.robot.codigo_error())
                self._json(200, st)
            else:
                self._json(404, {"ok": False, "error": "ruta no encontrada"})

        def do_POST(self):
            if not self._auth(): return
            ruta = self.path.split("?")[0]
            d = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
            if ruta == "/stop":
                ctl.cancelar.set()
                if ctl.robot: ctl.robot.stop()
                self._json(200, {"ok": True}); return
            if not ctl.candado.acquire(blocking=False):
                self._json(200, {"ok": False, "error": f"ocupado ({ctl.tarea})"}); return
            try:
                ctl.conectar()
                if ruta == "/inicializar": ctl.cancelar.clear(); ctl.robot.inicializar(); r = {}
                elif ruta == "/mover":
                    ctl.mover(float(d["x"]), float(d["y"]), float(d["z"]),
                              float(d.get("roll", 180)), float(d.get("pitch", 0)), float(d.get("yaw", 0)),
                              float(d.get("vel", 80)), bool(d.get("esperar", True)), not bool(d.get("pose_fija", False)))
                    r = {"posicion": ctl.robot.posicion()}
                elif ruta == "/pinza":
                    acc = d.get("accion", ""); esp = float(d.get("espera_s", 1.0))
                    {"abrir": lambda: ctl.robot.abrir_pinza(esp),
                     "cerrar": lambda: ctl.robot.cerrar_pinza(esp),
                     "detener": ctl.robot.detener_pinza}[acc]()
                    r = {}
                elif ruta == "/pick_place":
                    r = {"pasos": ctl.pick_place(d), "posicion": ctl.robot.posicion()}
                elif ruta == "/desconectar":
                    ctl.robot.desconectar(); ctl.robot = None; r = {}
                else:
                    self._json(404, {"ok": False, "error": "ruta no encontrada"}); return
                self._json(200, {"ok": True, **r})
            except Exception as e:
                traceback.print_exc()
                if ctl.robot: ctl.robot.stop()
                self._json(200, {"ok": False, "error": str(e)})
            finally:
                ctl.tarea = "libre"; ctl.candado.release()

    ThreadingHTTPServer(("0.0.0.0", args.puerto), Handler).serve_forever()


def ejecutar_cli(args):
    url = args.url + (args.valores[1] if args.cmd == "crudo" else ("/estado" if args.cmd == "estado" else "/" + args.cmd))
    metodo = "GET" if args.cmd == "estado" else "POST"
    datos = None
    if args.cmd == "crudo":
        metodo = args.valores[0].upper()
        datos = None if metodo == "GET" else json.loads(sys.stdin.read() or "{}")
    elif args.cmd == "mover":
        x, y, z = map(float, args.valores[:3])
        r, p, yaw = (list(map(float, args.valores[3:6])) + [180, 0, 0][len(args.valores[3:6]):])
        datos = {"x": x, "y": y, "z": z, "roll": r, "pitch": p, "yaw": yaw, "vel": args.vel}
    elif args.cmd == "pinza":
        datos = {"accion": args.valores[0], "espera_s": 1.0}
    elif args.cmd in ("inicializar", "stop", "desconectar"):
        datos = {}
    req = urllib.request.Request(url, method=metodo, data=None if datos is None else json.dumps(datos).encode(),
                                 headers={"X-Token": args.token, "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=180) as resp:
        res = json.loads(resp.read())
    print(json.dumps(res, ensure_ascii=False))
    sys.exit(0 if res.get("ok") else 1)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="modo", required=True)
    r = sub.add_parser("robot")
    r.add_argument("--puerto", type=int, default=8081)
    r.add_argument("--ip-robot", default=DEFAULT_IP_ROBOT)
    r.add_argument("--token", default=DEFAULT_TOKEN)
    r.add_argument("--simulado", action="store_true")
    r.add_argument("--timeout", type=float, default=30.0)
    r.add_argument("--tol-llegada", type=float, default=1.5)
    r.add_argument("--x-min", type=float, default=100); r.add_argument("--x-max", type=float, default=400)
    r.add_argument("--y-min", type=float, default=-300); r.add_argument("--y-max", type=float, default=300)
    r.add_argument("--z-min", type=float, default=60); r.add_argument("--z-max", type=float, default=300)
    r.add_argument("--radio-max", type=float, default=430)

    c = sub.add_parser("cli")
    c.add_argument("cmd"); c.add_argument("valores", nargs="*")
    c.add_argument("--url", default="http://127.0.0.1:8081")
    c.add_argument("--token", default=DEFAULT_TOKEN)
    c.add_argument("--vel", type=float, default=50)

    args = ap.parse_args()
    if args.modo == "robot": ejecutar_servidor_robot(args)
    elif args.modo == "cli": ejecutar_cli(args)