function [cola, info, det, imgPlan, seg, vision] = probar_deteccion(img, vision, cfg, mostrar)
% Detecta piezas y casillas del tangram en escala de grises (por aristas),
% empareja piezas sueltas con casillas libres y genera el plan de colocación.
%
% Puede ejecutarse de dos formas:
% 1) Directamente (sin argumentos): toma foto con la webcam USB y muestra el plan.
% 2) Llamada desde armar_tangram.m:
%    [cola, info, det, imgPlan, seg, vision] = probar_deteccion(img, vision, cfg, false)

carpeta = fileparts(mfilename('fullpath'));
if isempty(carpeta), carpeta = pwd; end

if nargin < 3 || isempty(cfg)
    cfg = configTangram();
end
if nargin < 2 || isempty(vision)
    vision = inicializarVision();
end
if nargin < 4 || isempty(mostrar)
    mostrar = (nargin == 0);
end

if nargin < 1 || isempty(img)
    cd(carpeta);
    if isempty(cfg.FOTO_DE_PRUEBA)
        cam = abrirCamara();
        for k = 1:10
            snapshot(cam);
        end
        img = snapshot(cam);
        clear cam
    else
        img = imread(cfg.FOTO_DE_PRUEBA);
    end
end
if size(img, 3) == 1
    img = repmat(img, 1, 1, 3);
end

%% 1. Detección geométrica y clasificación
[det, outFrame, seg] = detectarPiezas(img, vision);

validos = det([det.valido]);
piezas = validos(strcmp({validos.tipo}, 'pieza'));
casillas = validos(strcmp({validos.tipo}, 'casilla'));
colocadas = validos(strcmp({validos.tipo}, 'colocada'));

% Asegurar que ninguna pieza ya dentro del tablero (+10 mm) se cuente como suelta
if ~isempty(piezas) && ~isempty(seg.esquinasTablero)
    Emm = vision.pixelAMesa(seg.esquinasTablero);
    zonaTab = polybuffer(polyshape(Emm), 10);
    fueraTab = arrayfun(@(p) ~isinterior(zonaTab, p.cx, p.cy), piezas);
    piezas = piezas(fueraTab);
end

% Fijar escala del tablero y referencias de gris en la primera captura válida
if (~isfield(vision, 'sTabFijo') || isempty(vision.sTabFijo) || ~isfinite(vision.sTabFijo)) ...
        && ~isempty(seg.esquinasTablero)
    Emm = vision.pixelAMesa(seg.esquinasTablero);
    lado = mean(vecnorm(circshift(Emm, -1, 1) - Emm, 2, 2));
    vision.sTabFijo = lado / (2 * sqrt(2));
end

idxG = find(strcmp({validos.clave}, 'triangulo_grande'));
for k = idxG
    if strcmp(validos(k).subtipo, 'azul') && isfinite(validos(k).nivelGris) && ...
            (~isfield(vision, 'grisGrandeAzul') || ~isfinite(vision.grisGrandeAzul))
        vision.grisGrandeAzul = validos(k).nivelGris;
    elseif strcmp(validos(k).subtipo, 'rojo') && isfinite(validos(k).nivelGris) && ...
            (~isfield(vision, 'grisGrandeRojo') || ~isfinite(vision.grisGrandeRojo))
        vision.grisGrandeRojo = validos(k).nivelGris;
    end
end

if mostrar
    fprintf('\n%-4s %-9s %-18s %-7s %-7s %8s %-26s %s\n', 'id', 'tipo', 'clave', 'subtipo', ...
        'válido', 'área', 'aristas (mm)', 'motivo');
    for d = det
        fprintf('%-4d %-9s %-18s %-7s %-7s %8.0f %-26s %s\n', d.id, d.tipo, d.clave, ...
            d.subtipo, mat2str(d.valido), d.area, mat2str(round(d.aristas)), d.motivo);
    end
    fprintf('\nPiezas sueltas: %d | Casillas libres: %d | Ya colocadas: %d\n', ...
        numel(piezas), numel(casillas), numel(colocadas));
end

%% 2. Emparejamiento con el tablero y cola de movimientos
[cola, info] = emparejarConTablero(piezas, casillas, cfg, colocadas);
info.piezasSueltas = piezas;
info.casillasLibres = casillas;
info.yaColocadas = colocadas;

if mostrar && ~isempty(cola)
    disp(info.tabla);
    fprintf('Cola de colocación:\n');
    for p = cola
        nom = p.clave;
        if ~isempty(p.subtipo), nom = sprintf('%s (%s)', nom, p.subtipo); end
        fprintf('  %d. %-24s tomar (%6.1f, %6.1f) -> soltar (%6.1f, %6.1f)  giro %6.1f°  %s\n', ...
            p.orden, nom, p.agarre, p.soltar, p.dYaw, ternario(p.ok, '', ['NO: ' p.motivo]));
    end
end

%% 3. Dibujo del plan sobre la imagen
imgPlan = outFrame;
if isfield(info, 'casillasProyectadas') && ~isempty(info.casillasProyectadas)
    for c = 1:numel(info.casillasProyectadas)
        Vp = vision.mesaAPixel(info.casillasProyectadas{c});
        imgPlan = insertShape(imgPlan, 'Polygon', reshape(Vp', 1, []), 'Color', [255, 0, 255], 'LineWidth', 1);
    end
end
if ~isempty(cola)
    for p = cola
        pA = vision.mesaAPixel(p.agarre);
        pS = vision.mesaAPixel(p.soltar);
        Vc = vision.mesaAPixel(p.Vcolocada);
        imgPlan = insertShape(imgPlan, 'Polygon', reshape(Vc', 1, []), 'Color', [0, 255, 255], 'LineWidth', 2);
        imgPlan = insertShape(imgPlan, 'Line', [pA, pS], 'Color', [255, 0, 255], 'LineWidth', 1);
        imgPlan = insertMarker(imgPlan, pA, 'circle', 'Color', [0, 255, 0], 'Size', 6);
        imgPlan = insertText(imgPlan, pS, sprintf('%d', p.orden), 'FontSize', 10, ...
            'BoxColor', [255, 0, 255], 'TextColor', 'white');
    end
end

if mostrar
    carpetaFotos = fullfile(carpeta, '..', 'fotos');
    if ~exist(carpetaFotos, 'dir'), mkdir(carpetaFotos); end
    archivo = fullfile(carpetaFotos, 'plan_tangram.png');
    imwrite(imgPlan, archivo);
    fprintf('\nPlan dibujado en %s\n', archivo);
    if usejava('desktop')
        figure('Name', 'Plan del tangram'); imshow(imgPlan);
        title('Verde: sueltas | amarillo: casillas | cian: colocadas | magenta: tablero');
    end
end
end

function res = ternario(cond, valTrue, valFalse)
if cond
    res = valTrue;
else
    res = valFalse;
end
end