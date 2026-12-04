function [cola, info, det, imgPlan, seg, vision] = probar_deteccion(img, vision, cfg, mostrar)
% Corre la deteccion de piezas y casillas y arma el plan de colocacion
carpeta = fileparts(mfilename('fullpath'));
if isempty(carpeta), carpeta = pwd; end

if nargin < 3 || isempty(cfg), cfg = configTangram(); end
if nargin < 2 || isempty(vision), vision = inicializarVision(); end
if nargin < 4 || isempty(mostrar), mostrar = (nargin == 0); end

if nargin < 1 || isempty(img)
    cd(carpeta);
    if isempty(cfg.FOTO_DE_PRUEBA)
        cam = abrirCamara();
        for k = 1:10, snapshot(cam); end
        img = snapshot(cam);
        clear cam
    else
        img = imread(cfg.FOTO_DE_PRUEBA);
    end
end
if size(img, 3) == 1, img = repmat(img, 1, 1, 3); end

[det, outFrame, seg] = detectarPiezas(img, vision);
validos = det([det.valido]);
piezas = validos(strcmp({validos.tipo}, 'pieza'));
casillas = validos(strcmp({validos.tipo}, 'casilla'));
colocadas = validos(strcmp({validos.tipo}, 'colocada'));

if ~isempty(piezas) && ~isempty(seg.esquinasTablero)
    Emm = vision.pixelAMesa(seg.esquinasTablero);
    zonaTab = polybuffer(polyshape(Emm), 10);
    fueraTab = arrayfun(@(p) ~isinterior(zonaTab, p.cx, p.cy), piezas);
    piezas = piezas(fueraTab);
end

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
        'valido', 'area', 'aristas (mm)', 'motivo');
    for d = det
        fprintf('%-4d %-9s %-18s %-7s %-7s %8.0f %-26s %s\n', d.id, d.tipo, d.clave, ...
            d.subtipo, mat2str(d.valido), d.area, mat2str(round(d.aristas)), d.motivo);
    end
    fprintf('\nPiezas sueltas: %d | Casillas libres: %d | Ya colocadas: %d\n', ...
        numel(piezas), numel(casillas), numel(colocadas));
end

[cola, info] = emparejarConTablero(piezas, casillas, cfg, colocadas);
info.piezasSueltas = piezas;
info.casillasLibres = casillas;
info.yaColocadas = colocadas;

if mostrar && ~isempty(cola)
    disp(info.tabla);
    fprintf('Cola de colocacion:\n');
    for p = cola
        nom = p.clave;
        if ~isempty(p.subtipo), nom = sprintf('%s (%s)', nom, p.subtipo); end
        fprintf('  %d. %-24s tomar (%6.1f, %6.1f) -> soltar (%6.1f, %6.1f)  giro %6.1f°  %s\n', ...
            p.orden, nom, p.agarre, p.soltar, p.dYaw, ternario(p.ok, '', ['NO: ' p.motivo]));
    end
end

imgPlan = dibujarPlanTangram(outFrame, vision, cola, info);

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

function img = dibujarPlanTangram(img, vision, cola, info)
if isfield(info, 'casillasProyectadas') && ~isempty(info.casillasProyectadas)
    for c = 1:numel(info.casillasProyectadas)
        Vp = vision.mesaAPixel(info.casillasProyectadas{c});
        img = insertShape(img, 'Polygon', reshape(Vp', 1, []), 'Color', [255, 0, 255], 'LineWidth', 1);
    end
end
if ~isempty(cola)
    for p = cola
        pA = vision.mesaAPixel(p.agarre);
        pS = vision.mesaAPixel(p.soltar);
        img = insertShape(img, 'Polygon', reshape(vision.mesaAPixel(p.Vcolocada)', 1, []), ...
            'Color', [0, 255, 255], 'LineWidth', 2);
        img = insertShape(img, 'Line', [pA, pS], 'Color', [255, 0, 255], 'LineWidth', 1);
        img = insertMarker(img, pA, 'circle', 'Color', [0, 255, 0], 'Size', 6);
        img = insertText(img, pS, sprintf('%d', p.orden), 'FontSize', 10, ...
            'BoxColor', [255, 0, 255], 'TextColor', 'white');
    end
end
end

function res = ternario(cond, valTrue, valFalse)
if cond, res = valTrue; else, res = valFalse; end
end
