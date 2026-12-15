function vision = inicializarVision(archivoCalibracion)
% Carga la calibración cámara -> robot (hecha con las 4 esquinas del tablero en
% calibrar_con_tablero.m) y los parámetros de la detección en blanco y negro.
carpeta = fileparts(mfilename('fullpath'));
if nargin < 1 || isempty(archivoCalibracion)
    archivoCalibracion = fullfile(carpeta, 'calibracion_tablero.mat');
end

%% Parámetros de la detección (solo escala de grises y geometría, sin color)
vision.AREA_CIRCULO_PX = [3, 450];   % área del círculo blanco de agarre (px)
vision.UMBRAL_BLANCO_GRIS = 0.65;    % gris mínimo del círculo blanco

vision.TOL_ARISTA = 0.12;            % diferencia relativa para considerar dos aristas iguales
vision.TOL_ANGULO = 12;              % ° de tolerancia para ángulo recto (cuadrado)
vision.TOL_GRUPO_TRI = 0.15;         % triángulos con hipotenusas a menos de 15 % = mismo grupo
vision.RELLENO_MIN = 0.78;           % área del polígono / área de la mancha aceptada
vision.RELLENO_MAX = 1.25;

% Máscara en escala de grises por arista y escala SOLO para triangulo_grande (rojo vs azul)
vision.EROSION_MASCARA_GRANDE_PX = 4;
vision.UMBRAL_GRIS_AZUL_ROJO = 0.39;
vision.grisGrandeAzul = NaN;
vision.grisGrandeRojo = NaN;
vision.sTabFijo = NaN;

% Validador (validarTangram.m): solo piezas que existen en el tangram
vision.VALIDACION.TOL_ARISTA = 0.15;
vision.VALIDACION.TOL_ANGULO = 12;
vision.VALIDACION.TOL_TAMANO = 0.25;

% Segmentación por aristas (Canny más fuerte para webcam real)
vision.SEGMENTACION = struct( ...
    'CANNY_UMBRALES', [0.04, 0.11], ...
    'CANNY_SIGMA', 1.0, ...
    'UMBRAL_OSCURO', 0.06, ...
    'BORDE_MIN_PX', 15, ...
    'EXPANSION_CASILLA_PX', 2);

%% Parámetros del lente (camaraPara2.mat). Solo se usan si la foto tiene su resolución.
datosCam = load(fullfile(carpeta, 'camaraPara2.mat'));
vision.cameraParams = extraerParametrosCamara(datosCam);

%% Calibración píxel -> mm del robot
if exist(archivoCalibracion, 'file') ~= 2
    error(['No existe %s.\nCorre primero calibrar_con_tablero.m con las coordenadas del ' ...
        'robot de las 4 esquinas del tablero.'], archivoCalibracion);
end
cal = load(archivoCalibracion);
vision.calibracion = cal;
vision.pixelesAMesa = cal.pixelesAMesa;
vision.pixelAMesa = @(px) transformPointsForward(cal.pixelesAMesa, px);
vision.mesaAPixel = @(xy) transformPointsInverse(cal.pixelesAMesa, xy);
vision.tamImagen = cal.tamImagen;

if isfield(cal, 'puntosImagen') && isequal(size(cal.puntosImagen), [4, 2])
    vision.SEGMENTACION.ESQUINAS_TABLERO_REF = cal.puntosImagen;
end

if isfield(cal, 'puntosROI') && ~isempty(cal.puntosROI)
    vision.roiMask = poly2mask(cal.puntosROI(:, 1), cal.puntosROI(:, 2), ...
        cal.tamImagen(1), cal.tamImagen(2));
else
    vision.roiMask = true(cal.tamImagen);
end
vision.yawRegla = 0;
end

function cp = extraerParametrosCamara(ws)
esValido = @(v) isa(v, 'cameraParameters') || isa(v, 'cameraIntrinsics');
f = fieldnames(ws);
for k = 1:numel(f)
    if esValido(ws.(f{k}))
        cp = ws.(f{k});
        return;
    end
end
error('camaraPara2.mat no tiene parámetros de cámara.');
end