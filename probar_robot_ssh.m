%% Prueba de la conexión MATLAB -> (SSH) -> Raspberry -> robot Lite 6
% Córrelo por secciones (Ctrl+Enter). Antes:
%   1. Esta computadora conectada al Wi-Fi RED_Tangram (o donde se vea la Raspberry).
%   2. Llave instalada una vez: raspberry\llave_windows.bat
%   3. Robot encendido y conectado por cable a la Raspberry (robot en 192.168.1.177).
clear; clc;
cfg = configTangram();          % CONEXION_ROBOT = 'ssh', SSH_HOST = '192.168.50.1'
robot = RobotRemoto(cfg);
fprintf('Raspberry: %s@%s por %s (llave %s)\n', robot.SshUsuario, robot.SshHost, ...
    robot.Conexion, robot.SshLlave);

%% 1. ¿Responde la Raspberry? (no mueve nada)
e = robot.estado()

%% 2. Conectar con el robot (habilita motores, NO mueve)
robot.inicializar();
e = robot.estado();
fprintf('Robot conectado. Posición actual: %s\n', mat2str(round(e.posicion(:)', 1)));

%% 3. Primer movimiento: pose de foto, LENTO (revisa que el área esté libre)
assert(strcmpi(input('¿Área del robot libre? (s/n): ', 's'), 's'), 'Cancelado.');
p = robot.mover(cfg.POSE_FOTO(1:3), cfg.POSE_FOTO(4:6), 30, true);
fprintf('Llegó a %s\n', mat2str(round(p(:)', 1)));

%% 4. Pinza
robot.pinza('abrir');
robot.pinza('cerrar');
robot.pinza('abrir');

%% 5. Movimiento corto (sube/baja 30 mm en Z sobre la pose de foto)
robot.mover(cfg.POSE_FOTO(1:3) - [0 0 30], cfg.POSE_FOTO(4:6), 30);
robot.mover(cfg.POSE_FOTO(1:3), cfg.POSE_FOTO(4:6), 30);
disp('Prueba completa.');

%% Paro (córrelo cuando quieras)
% robot.stop();
