% Script para probar el Lite 6 ya sea por SSH o mandando coordenadas a mano
clear; clc;
SECCION_MODO = 'ssh';

switch lower(SECCION_MODO)
    case 'ssh'
        cfg = configTangram();
        robot = RobotRemoto(cfg);
        fprintf('Raspberry: %s@%s por %s (llave %s)\n', robot.SshUsuario, robot.SshHost, ...
            robot.Conexion, robot.SshLlave);
        e = robot.estado(); disp(e);
        robot.inicializar();
        e = robot.estado();
        fprintf('Robot conectado. Posicion actual: %s\n', mat2str(round(e.posicion(:)', 1)));
        if strcmpi(input('¿Area del robot libre? (s/n): ', 's'), 's')
            p = robot.mover(cfg.POSE_FOTO(1:3), cfg.POSE_FOTO(4:6), 30, true);
            fprintf('Llego a %s\n', mat2str(round(p(:)', 1)));
            robot.pinza('abrir');
            robot.pinza('cerrar');
            robot.pinza('abrir');
            robot.mover(cfg.POSE_FOTO(1:3) - [0 0 30], cfg.POSE_FOTO(4:6), 30);
            robot.mover(cfg.POSE_FOTO(1:3), cfg.POSE_FOTO(4:6), 30);
            disp('Prueba SSH completa.');
        else
            disp('Prueba SSH cancelada.');
        end

    case 'coordenadas'
        assert(exist(fullfile(pwd, 'prueba_movimiento.py'), 'file') == 2, ...
            'No se encontro prueba_movimiento.py en %s', pwd);
        if count(py.sys.path, pwd) == 0
            insert(py.sys.path, int32(0), pwd);
        end
        mod = py.importlib.import_module('prueba_movimiento');
        py.importlib.reload(mod);

        IP_ROBOT  = '172.23.254.151';
        VELOCIDAD = int32(80);
        LIMITES.x = [150, 400];
        LIMITES.y = [-260, 260];
        LIMITES.z = [55, 300];
        ejecutarPrueba(mod, IP_ROBOT, VELOCIDAD, LIMITES);

    otherwise
        error('Modo no reconocido: %s', SECCION_MODO);
end

function ejecutarPrueba(mod, ip, velocidad, limites)
robot = mod.PruebaLite6(ip);
limpieza = onCleanup(@() detenerYDesconectar(robot));
robot.inicializar();
robot.ir_a_home(velocidad);

while true
    fprintf('\n--- MENU DE PRUEBA LITE 6 ---\n');
    fprintf('  [1] Ingresar nuevas coordenadas (X, Y, Z, Roll, Pitch, Yaw)\n');
    fprintf('  [0] Volver a posicion inicial (Home)\n');
    fprintf('  [5] STOP (detener el robot)\n');
    fprintf('  [9] Salir y desconectar\n');
    opcion = str2double(strtrim(input('Selecciona una opcion: ', 's')));
    if isnan(opcion), continue; end

    switch opcion
        case 1
            x     = leerNumero('  X (mm)     [ej. 220]: ');
            y     = leerNumero('  Y (mm)     [ej. 50] : ');
            z     = leerNumero('  Z (mm)     [ej. 120]: ');
            roll  = leerNumero('  Roll (°)   [180]    : ', 180);
            pitch = leerNumero('  Pitch (°)  [-10]    : ', -10);
            yaw   = leerNumero('  Yaw (°)    [0]      : ', 0);
            if ~dentroDeLimites([x, y, z], limites)
                fprintf('Movimiento RECHAZADO: fuera de limites.\n');
                continue;
            end
            robot.mover_a(x, y, z, roll, pitch, yaw, velocidad);
        case 0
            robot.ir_a_home(velocidad);
        case 5
            robot.stop();
            fprintf('!!! STOP EJECUTADO !!!\n');
        case 9
            break;
        otherwise
            fprintf('Opcion no valida.\n');
    end
end
end

function v = leerNumero(prompt, porDefecto)
while true
    s = strtrim(input(prompt, 's'));
    if isempty(s) && nargin > 1
        v = porDefecto; return;
    end
    v = str2double(s);
    if isfinite(v), return; end
    fprintf('  "%s" no es un numero valido.\n', s);
end
end

function ok = dentroDeLimites(xyz, limites)
ok = xyz(1) >= limites.x(1) && xyz(1) <= limites.x(2) && ...
     xyz(2) >= limites.y(1) && xyz(2) <= limites.y(2) && ...
     xyz(3) >= limites.z(1) && xyz(3) <= limites.z(2);
end

function detenerYDesconectar(robot)
try, robot.stop(); catch, end
try, robot.desconectar(); catch, end
end
