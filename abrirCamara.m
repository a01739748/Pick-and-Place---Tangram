function cam = abrirCamara()
% Abre la webcam con la configuración usada en la detección (resolución, exposición
% y balance de blancos manuales). Compartida por prueba1.m y armar_tangram.m.
%
% FUENTE_CAMARA:
%   'local'     -> la C170 conectada por USB a esta computadora
%   'http'      -> la C170 en la Raspberry, por la red RED_Tangram con servidor_camara.py
%                  (no necesita el Raspberry Pi Blockset; funciona en Mac y Windows).
%                  Exposición y balance se fijan en la Raspberry (servicio del servidor).
%   'raspberry' -> la C170 conectada a la Raspberry Pi 5; MATLAB pide cada foto por la
%                  red (Raspberry Pi Blockset: raspi + webcam). Datos de conexión en
%                  credencialesRaspberry.m
% En todos los casos se usa snapshot(cam) igual, así que el resto del código no cambia.
FUENTE_CAMARA = 'local';   % la Raspberry ya no sirve fotos: la C170 va a esta computadora

RESOLUCION = "640x480";   % debe coincidir con dbfx.m y con camaraPara2.mat
% Mismos valores de siempre (no cambiar: la detección de color depende de ellos)
EXPOSICION      = -8;     % Windows: 2^-7 s = 7.8 ms
BALANCE_BLANCOS = 6500;   % K

switch FUENTE_CAMARA
    case 'local'
        try
            cam = webcam("Webcam C170");
            cam.Resolution = RESOLUCION;
            cam.ExposureMode = "manual";
            cam.WhiteBalanceMode = "manual";
            cam.Exposure = EXPOSICION; %-6 /-7
            cam.WhiteBalance = BALANCE_BLANCOS; %5250 / 5850
        catch ME
            error('No se pudo acceder o configurar la cámara: %s', ME.message);
        end

    case 'http'
        r = credencialesRaspberry();
        cam = CamaraHTTP(r.urlCamara);
        fprintf('Cámara por RED_Tangram: %s\n', r.urlCamara);

    case 'raspberry'
        cam = abrirCamaraRaspberry(char(RESOLUCION), EXPOSICION, BALANCE_BLANCOS);

    otherwise
        error('FUENTE_CAMARA desconocida: %s', FUENTE_CAMARA);
end
end

function cam = abrirCamaraRaspberry(resolucion, exposicion, balanceBlancos)
% La conexión se guarda (persistent) para reutilizarla entre corridas y para que no se
% cierre mientras la cámara está en uso.
persistent mypi ipConectada
r = credencialesRaspberry();
assert(~isempty(r.ip) && ~isempty(r.usuario), ...
    'Llena la IP y el usuario de la Raspberry en credencialesRaspberry.m');

if isempty(mypi) || ~strcmp(ipConectada, r.ip)
    fprintf('Conectando con la Raspberry en %s...\n', r.ip);
    mypi = raspi(r.ip, r.usuario, r.contrasena);
    ipConectada = r.ip;
end

% Elige la C170 entre las cámaras que ve la Raspberry (o la primera)
camaras = cellstr(string(mypi.AvailableWebcams));
assert(~isempty(camaras), 'La Raspberry no detecta ninguna webcam.');
i = find(contains(camaras, 'C170') | contains(camaras, '080b'), 1);   % 046d:080b = C170
if isempty(i)
    i = 1;
    warning('No se encontró la C170 por nombre; se usa "%s".', camaras{1});
end
cam = webcam(mypi, camaras{i}, resolucion);
snapshot(cam);   % arranca la captura antes de fijar los controles

fijarControlesV4L2(mypi, r.dispositivo, exposicion, balanceBlancos);
end

function fijarControlesV4L2(mypi, dispositivo, exposicion, balanceBlancos)
% Fija exposición y balance de blancos manuales en la Raspberry con v4l2-ctl, con los
% mismos valores que en Windows. Los nombres de los controles cambian según la
% versión del kernel, así que se detectan.
%   Exposición: Windows usa 2^valor segundos; v4l2 usa unidades de 100 us.
expV4L2 = round(2^exposicion / 100e-6);   % -7 -> 78
ctrls = system(mypi, sprintf('v4l2-ctl -d %s --list-ctrls', dispositivo));

if contains(ctrls, 'exposure_time_absolute')            % kernels recientes
    cmds = {sprintf('auto_exposure=1'), sprintf('exposure_time_absolute=%d', expV4L2), ...
            'white_balance_automatic=0', sprintf('white_balance_temperature=%d', balanceBlancos)};
    leer = 'auto_exposure,exposure_time_absolute,white_balance_automatic,white_balance_temperature';
else                                                    % nombres anteriores
    cmds = {sprintf('exposure_auto=1'), sprintf('exposure_absolute=%d', expV4L2), ...
            'white_balance_temperature_auto=0', sprintf('white_balance_temperature=%d', balanceBlancos)};
    leer = 'exposure_auto,exposure_absolute,white_balance_temperature_auto,white_balance_temperature';
end

% Primero se apaga el modo automático y después se fija el valor
for k = 1:numel(cmds)
    try
        system(mypi, sprintf('v4l2-ctl -d %s -c %s', dispositivo, cmds{k}));
    catch ME
        warning('No se pudo aplicar "%s" en la Raspberry: %s', cmds{k}, ME.message);
    end
end
fprintf('Cámara en la Raspberry:\n%s', system(mypi, ...
    sprintf('v4l2-ctl -d %s --get-ctrl=%s', dispositivo, leer)));
end
