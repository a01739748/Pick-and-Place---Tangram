%% Calibración cámara -> robot con las 4 esquinas del tablero de tangram
% 1. Toma una foto con la webcam USB de Windows ('camara'), con la Raspberry ('raspberry')
%    o usa una foto guardada ('archivo').
% 2. Encuentra solo (en blanco y negro, por aristas) las 4 esquinas del tablero:
%    E1 arriba-izquierda, E2 arriba-derecha, E3 abajo-derecha, E4 abajo-izquierda
%    (tal como se ven en la FOTO).
% 3. Con las coordenadas del robot de esas esquinas calcula la transformación
%    píxel -> mm del robot y la guarda en calibracion_tablero.mat.
%    Revisa que las 4 esquinas sean consistentes: si una está mal medida (o con la
%    etiqueta cambiada) lo avisa y calibra con las otras 3.
clear; clc; close all;

%% Configuración
FUENTE_FOTO = 'camara'; % 'camara' = webcam USB Windows | 'archivo' | 'raspberry'
ARCHIVO_FOTO = fullfile('..', 'fotos', 'foto_tablero_solo.jpeg');

% Coordenadas del robot (mm) de cada esquina, en el orden de la FOTO (E1..E4).
% En la foto, hacia abajo es +X del robot y hacia la derecha es +Y.
ESQUINAS_ROBOT_MM = [
    149, -152;   % E1 arriba-izquierda
    150,  -26;   % E2 arriba-derecha
    267,  -28;   % E3 abajo-derecha
    267, -158];  % E4 abajo-izquierda
Z_ESQUINAS = 88;

TOL_CONSISTENCIA_MM = 8; % error máximo aceptado al predecir una esquina con las otras 3
PASO_REJILLA_MM = 25;    % rejilla de verificación dibujada sobre la foto

carpeta = fileparts(mfilename('fullpath'));
if isempty(carpeta), carpeta = pwd; end
cd(carpeta);

%% 1. Foto
carpetaFotos = fullfile(carpeta, '..', 'fotos');
if ~exist(carpetaFotos, 'dir'), mkdir(carpetaFotos); end

switch FUENTE_FOTO
    case 'camara'
        cam = abrirCamara();
        limpiezaCam = onCleanup(@() clearCamara(cam)); %#ok<NASGU>
        for k = 1:12
            snapshot(cam);
        end
        img = snapshot(cam);
        clear limpiezaCam;
        archivoFoto = fullfile(carpetaFotos, sprintf('foto_calibracion_%s.png', ...
            char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'))));
        imwrite(img, archivoFoto);
        fprintf('Foto de webcam %dx%d guardada en %s\n', size(img, 2), size(img, 1), archivoFoto);
    case 'raspberry'
        [img, archivoFoto] = tomarFotoRaspberry(carpetaFotos);
    case 'archivo'
        archivoFoto = ARCHIVO_FOTO;
        img = imread(archivoFoto);
    otherwise
        error('FUENTE_FOTO no válida: %s (usa ''camara'', ''archivo'' o ''raspberry'')', FUENTE_FOTO);
end

if size(img, 3) == 1, img = repmat(img, 1, 1, 3); end
datosCam = load('camaraPara2.mat');
f = fieldnames(datosCam);
cp = datosCam.(f{find(cellfun(@(n) isa(datosCam.(n), 'cameraParameters') || isa(datosCam.(n), 'cameraIntrinsics'), f), 1)});
if isequal([size(img, 1), size(img, 2)], cp.ImageSize)
    img = undistortImage(img, cp);
    fprintf('Distorsión del lente corregida (640x480).\n');
else
    fprintf('Foto %dx%d (la calibración del lente es %dx%d): se usa sin corregir distorsión.\n', ...
        size(img, 2), size(img, 1), cp.ImageSize(2), cp.ImageSize(1));
end

%% 2. Esquinas del tablero (blanco y negro, por aristas)
seg = segmentarPorAristas(img);
E = seg.esquinasTablero;
if isempty(E)
    if usejava('desktop')
        figure; imshow(img);
        title('No se encontró el tablero: haz clic en E1 arr-izq, E2 arr-der, E3 abj-der, E4 abj-izq');
        [u, v] = ginput(4);
        E = [u, v];
    else
        error('No se encontró el tablero en la foto.');
    end
end
nombres = {'E1 arriba-izq', 'E2 arriba-der', 'E3 abajo-der', 'E4 abajo-izq'};
fprintf('\nEsquinas del tablero en la foto (px):\n');
for i = 1:4
    fprintf('  %-14s u = %6.1f  v = %6.1f\n', nombres{i}, E(i, :));
end

%% 3. Consistencia de las coordenadas del robot
R = ESQUINAS_ROBOT_MM;
assert(all(isfinite(R(:))), 'Llena ESQUINAS_ROBOT_MM con las coordenadas del robot.');
errPred = zeros(4, 1); pred = zeros(4, 2);
for i = 1:4
    k = setdiff(1:4, i);
    T3 = fitgeotform2d(E(k, :), R(k, :), 'affine');
    pred(i, :) = transformPointsForward(T3, E(i, :));
    errPred(i) = norm(pred(i, :) - R(i, :));
end
fprintf('\nCada esquina predicha con las otras 3 (afín):\n');
for i = 1:4
    fprintf('  %-14s medida (%6.1f, %6.1f)  predicha (%6.1f, %6.1f)  diferencia %5.1f mm\n', ...
        nombres{i}, R(i, :), pred(i, :), errPred(i));
end

descartada = 0;
if max(errPred) <= TOL_CONSISTENCIA_MM
    T = fitgeotform2d(E, R, 'projective'); % exacta en las 4 esquinas
    metodo = 'projective (4 esquinas)';
else
    puntaje = inf(4, 1);
    for i = 1:4
        k = setdiff(1:4, i);
        T3 = fitgeotform2d(E(k, :), R(k, :), 'affine');
        A = T3.A(1:2, 1:2);
        sv = svd(A);
        puntaje(i) = abs(sv(1) / sv(2) - 1);
    end
    [~, descartada] = min(puntaje);
    k = setdiff(1:4, descartada);
    T = fitgeotform2d(E(k, :), R(k, :), 'affine');
    metodo = sprintf('affine (3 esquinas, sin %s)', nombres{descartada});
    warning(['Las 4 esquinas no son consistentes (hasta %.1f mm). Se calibra con 3 y se ' ...
        'descarta %s: medida (%.1f, %.1f), según las otras debería ser (%.1f, %.1f). ' ...
        'Vuelve a medirla con el robot.'], max(errPred), nombres{descartada}, ...
        R(descartada, 1), R(descartada, 2), pred(descartada, 1), pred(descartada, 2));
end
fprintf('\nTransformación: %s\n', metodo);

%% 4. Revisión: tamaño del tablero y escala
Emm = transformPointsForward(T, E);
lados = vecnorm(circshift(Emm, -1, 1) - Emm, 2, 2);
fprintf('Lados del tablero según la calibración (mm): arriba %.1f, der %.1f, abajo %.1f, izq %.1f\n', lados);
fprintf('Escala aproximada: %.3f mm/px\n', mean(lados) / mean(vecnorm(circshift(E, -1, 1) - E, 2, 2)));
fprintf('Ejes en la foto: hacia la derecha -> (%.2f, %.2f) mm/px en (X, Y) del robot\n', ...
    transformPointsForward(T, E(1, :) + [1, 0]) - transformPointsForward(T, E(1, :)));
fprintf('                 hacia abajo      -> (%.2f, %.2f) mm/px en (X, Y) del robot\n', ...
    transformPointsForward(T, E(1, :) + [0, 1]) - transformPointsForward(T, E(1, :)));

%% 5. Guardar
pixelesAMesa = T;
puntosImagen = E;
puntosMesa_mm = R;
tamImagen = [size(img, 1), size(img, 2)];
esquinaDescartada = descartada;
fecha = char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss'));
archivoSalida = fullfile(carpeta, 'calibracion_tablero.mat');
if exist(archivoSalida, 'file') == 2
    copyfile(archivoSalida, fullfile(carpeta, sprintf('calibracion_tablero_respaldo_%s.mat', ...
        char(datetime('now', 'Format', 'yyyyMMdd_HHmmss')))));
end
save(archivoSalida, 'pixelesAMesa', 'puntosImagen', 'puntosMesa_mm', 'tamImagen', ...
    'metodo', 'esquinaDescartada', 'fecha', 'archivoFoto', 'Z_ESQUINAS');
fprintf('Calibración guardada en %s\n', archivoSalida);

%% 6. Imagen de verificación: rejilla de coordenadas del robot sobre la foto
out = img;
xs = PASO_REJILLA_MM * floor(min(R(:, 1)) / PASO_REJILLA_MM - 2) : PASO_REJILLA_MM : ...
     PASO_REJILLA_MM * ceil(max(R(:, 1)) / PASO_REJILLA_MM + 2);
ys = PASO_REJILLA_MM * floor(min(R(:, 2)) / PASO_REJILLA_MM - 4) : PASO_REJILLA_MM : ...
     PASO_REJILLA_MM * ceil(max(R(:, 2)) / PASO_REJILLA_MM + 4);
for x = xs
    p = transformPointsInverse(T, [repmat(x, numel(ys), 1), ys(:)]);
    out = insertShape(out, 'Line', reshape(p', 1, []), 'Color', [0, 200, 255], 'LineWidth', 1);
    out = insertText(out, p(1, :), sprintf('X%d', x), 'FontSize', 8, 'BoxOpacity', 0.4);
end
for y = ys
    p = transformPointsInverse(T, [xs(:), repmat(y, numel(xs), 1)]);
    out = insertShape(out, 'Line', reshape(p', 1, []), 'Color', [255, 160, 0], 'LineWidth', 1);
    out = insertText(out, p(1, :), sprintf('Y%d', y), 'FontSize', 8, 'BoxOpacity', 0.4);
end
for i = 1:4
    color = [0, 255, 0];
    if i == descartada, color = [255, 0, 0]; end
    out = insertMarker(out, E(i, :), 'x-mark', 'Color', color, 'Size', 10);
    out = insertText(out, E(i, :) + [6, 4], sprintf('E%d (%.0f, %.0f)', i, R(i, :)), ...
        'FontSize', 9, 'BoxColor', color, 'TextColor', 'black');
    if i == descartada
        out = insertMarker(out, transformPointsInverse(T, R(i, :)), 'circle', ...
            'Color', [255, 0, 0], 'Size', 8);
    end
end
archivoImg = fullfile(carpetaFotos, 'calibracion_resultado.png');
imwrite(out, archivoImg);
fprintf('Imagen de verificación: %s\n', archivoImg);
if usejava('desktop')
    figure('Name', 'Calibración'); imshow(out);
    title(sprintf('Calibración: %s', metodo));
end

function clearCamara(cam) %#ok<INUSD>
clear cam;
end