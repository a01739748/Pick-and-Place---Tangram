import time
from xarm.wrapper import XArmAPI


class PruebaLite6:
    def __init__(self, ip_robot="172.23.254.151"):
        # is_radian=False fija grados por defecto; check_tcp_limit=False evita bloqueos de hilo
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

    def ir_a_home(self, velocidad=80):
        self.arm.set_state(0)
        x, y, z, r, p, yaw = self.home
        return self.arm.set_position(
            x=x, y=y, z=z, roll=r, pitch=p, yaw=yaw,
            speed=velocidad, mvacc=800, wait=False
        )

    def mover_a(self, x, y, z, roll=180.0, pitch=-10.0, yaw=0.0, velocidad=80):
        x, y, z = float(x), float(y), float(z)
        roll, pitch, yaw = float(roll), float(pitch), float(yaw)

        if (x**2 + y**2)**0.5 > 430.0:
            raise ValueError(f"Coordenada fuera de alcance seguro: X={x}, Y={y}")

        self.arm.set_state(0)
        return self.arm.set_position(
            x=x, y=y, z=z, roll=roll, pitch=pitch, yaw=yaw,
            speed=velocidad, mvacc=800, wait=False
        )

    def mover_tool(self, dx=0.0, dy=0.0, dz=0.0, velocidad=20):
        """Movimiento relativo en el marco de la herramienta (TCP).
        Con roll=180 el eje Z de la herramienta apunta hacia abajo: dz > 0 baja."""
        self.arm.set_state(0)
        return self.arm.set_tool_position(
            x=float(dx), y=float(dy), z=float(dz),
            speed=velocidad, mvacc=800, wait=False
        )

    # --- Estado (MATLAB espera con un bucle propio para que Ctrl+C siga funcionando) ---
    def esta_moviendo(self):
        return bool(self.arm.get_is_moving())

    def codigo_error(self):
        return int(self.arm.error_code)

    def posicion(self):
        code, pos = self.arm.get_position()
        if code != 0:
            raise RuntimeError(f"get_position falló con código {code}")
        return [float(v) for v in pos]

    # --- Pinza del Lite 6 (sin retroalimentación: se espera un tiempo fijo) ---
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