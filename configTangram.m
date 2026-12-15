function cfg = configTangram()
% Configuración compartida por armar_tangram.m y probar_deteccion.m

% --- Dónde se arma la figura ---
% true : las piezas se colocan DIRECTAMENTE sobre las casillas del tablero impreso.
% false: se arma en una copia del tablero desplazada cfg.DESPLAZAMIENTO_MM.
cfg.ARMAR_EN_TABLERO  = true;
% Solo si ARMAR_EN_TABLERO = false: desplazamiento (mm, marco del robot).
% +Y = hacia la derecha en la foto, +X = hacia abajo.
cfg.DESPLAZAMIENTO_MM = [0, 180];
cfg.ESCALAR_TABLERO   = true;   % escala el tablero al tamaño real de las piezas
cfg.TOL_ESCALA        = 0.02;   % diferencias menores a 2 % no se escalan
cfg.TOL_VERTICE_MM    = 6;      % error máximo aceptado por vértice al colocar

% Foto guardada en lugar de la webcam (para probar sin cámara); '' = webcam de esta PC
cfg.FOTO_DE_PRUEBA = '';

% --- Robot (UFactory Lite 6) ---
% El robot lo mueve la Raspberry (robot en 192.168.1.157, por su Ethernet) con los
% comandos que manda MATLAB. 'ssh': por SSH con llave (ver raspberry\llave_windows.bat).
cfg.CONEXION_ROBOT = 'ssh';             % 'ssh' | 'http'
cfg.SSH_HOST       = '192.168.50.1';    % Raspberry en RED_Tangram (o 'rpi5-A01413199.local')
cfg.SSH_USUARIO    = 'a01413199';
cfg.SSH_LLAVE      = '';                % '' = %USERPROFILE%\.ssh\tangram_pi
cfg.URL_ROBOT      = 'http://192.168.50.1:8081';   % solo modo 'http'
cfg.TOKEN_ROBOT    = 'tangram2026';
cfg.Z_AGARRE  = 86;                 % tomar la pieza (mm)
cfg.Z_PLACE   = 90;                 % soltar la pieza (mm)
cfg.ROLL      = 180;
cfg.PITCH     = 0;
cfg.YAW_AGARRE = 0;                 % yaw de la herramienta al tomar
cfg.SIGNO_YAW  = +1;                % si las piezas giran al revés, cambia a -1
cfg.POSE_FOTO  = [150, 0, 200, 180, 0, 0];   % pose que no tapa la cámara
cfg.Z_SEGURA   = cfg.POSE_FOTO(3);
cfg.VEL_TRASLADO = int32(80);
cfg.VEL_VERTICAL = int32(20);
cfg.ESPERA_PINZA = 1.0;
cfg.TIMEOUT_S    = 30;
cfg.TOL_LLEGADA  = 1.5;
cfg.CALENTAMIENTO_CAMARA_S = 1;     % s (mínimo 10 cuadros) para que la webcam ajuste la imagen

% Límites de seguridad en XY (mm)
cfg.LIMITES.x = [100, 400];
cfg.LIMITES.y = [-300, 300];

% Compensación de orientación (datos.txt). Requiere crearCompensacion.m y
% compensarOrientacion.m, que NO venían en el zip: déjala en false.
cfg.USAR_COMPENSACION = false;

% ThingSpeak (registro de poses en paralelo; no controla al robot)
cfg.THINGSPEAK.USAR                 = false;
cfg.THINGSPEAK.ENVIAR_EN_SIMULACION = false;
cfg.THINGSPEAK.ESPERA_FINAL_MAX_S   = 300;
end