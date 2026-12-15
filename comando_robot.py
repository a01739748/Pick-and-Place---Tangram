#!/usr/bin/env python3
"""Manda comandos al servidor del robot desde la terminal (en la Raspberry o por SSH).

    comando_robot.py estado
    comando_robot.py inicializar
    comando_robot.py mover X Y Z [ROLL PITCH YAW] [--vel 50]
    comando_robot.py pinza abrir|cerrar|detener
    comando_robot.py pick AX AY SX SY [--yaw-soltar 45]     (tomar en A, soltar en S)
    comando_robot.py stop
    comando_robot.py crudo POST /pick_place  < datos.json   (lo usa MATLAB por SSH)

Ejemplo por SSH desde la laptop:
    ssh a01413199@<raspberry> /opt/tangram/comando_robot.py mover 250 0 150
"""
import argparse
import json
import sys
import urllib.request

URL = "http://127.0.0.1:8081"


def token():
    try:
        return open("/opt/tangram/token").read().strip()
    except OSError:
        return "tangram2026"


def pedir(ruta, datos=None):
    req = urllib.request.Request(URL + ruta, method="GET" if datos is None else "POST",
                                 data=None if datos is None else json.dumps(datos).encode(),
                                 headers={"X-Token": token(), "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=180) as r:
        return json.loads(r.read())


def main():
    global URL
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("comando")
    ap.add_argument("valores", nargs="*")
    ap.add_argument("--url", default=URL, help="servidor (por defecto el local, puerto 8081)")
    ap.add_argument("--vel", type=float, default=50)
    ap.add_argument("--yaw-soltar", type=float, default=0)
    ap.add_argument("--z-segura", type=float, default=200)
    ap.add_argument("--z-agarre", type=float, default=86)
    ap.add_argument("--z-soltar", type=float, default=90)
    a = ap.parse_args()
    URL = a.url
    v = a.valores
    c = a.comando
    if c == "crudo":                   # MATLAB por SSH: método y ruta; JSON por la entrada estándar
        metodo, ruta = v[0].upper(), v[1]
        datos = None if metodo == "GET" else json.loads(sys.stdin.read() or "{}")
        try:
            r = pedir(ruta, datos)
        except Exception as e:  # noqa: BLE001 - se informa a MATLAB en JSON
            r = {"ok": False, "error": f"servidor del robot no responde: {e}"}
    elif c == "estado":
        r = pedir("/estado")
    elif c in ("inicializar", "stop", "desconectar"):
        r = pedir("/" + c, {})
    elif c == "mover":
        x, y, z = map(float, v[:3])
        roll, pitch, yaw = (list(map(float, v[3:6])) + [180, 0, 0][len(v[3:6]):])
        r = pedir("/mover", {"x": x, "y": y, "z": z, "roll": roll, "pitch": pitch, "yaw": yaw,
                             "vel": a.vel, "esperar": True})
    elif c == "pinza":
        r = pedir("/pinza", {"accion": v[0], "espera_s": 1.0})
    elif c == "pick":
        ax, ay, sx, sy = map(float, v[:4])
        r = pedir("/pick_place", {"agarre": [ax, ay], "soltar": [sx, sy], "z_segura": a.z_segura,
                                  "z_agarre": a.z_agarre, "z_soltar": a.z_soltar,
                                  "orient_agarre": [180, 0, 0], "orient_soltar": [180, 0, a.yaw_soltar],
                                  "vel_traslado": a.vel, "vel_vertical": 20, "espera_pinza": 1.0})
    else:
        ap.error(f"comando desconocido: {c}")
    print(json.dumps(r, ensure_ascii=False))
    sys.exit(0 if r.get("ok") else 1)


if __name__ == "__main__":
    main()
