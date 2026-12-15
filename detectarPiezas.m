function [det, outFrame, seg] = detectarPiezas(frame, vision)
% Detecta las figuras SOLO en blanco y negro (escala de grises, por aristas) y las
% clasifica por GEOMETRÍA: tamaño de aristas y separación entre vértices.
% - Pieza suelta (fuera del tablero): tiene círculo blanco en el centro -> tipo = 'pieza'.
% - Casilla libre (dentro del tablero): NO tiene círculo blanco -> tipo = 'casilla'.
% - Pieza ya colocada (dentro del tablero): SÍ tiene círculo blanco -> tipo = 'colocada'.
% - Triángulos grandes: se distinguen 'azul' vs 'rojo' usando únicamente una máscara
%   en escala de grises construida a partir de la región segmentada por aristas y escala.
frame = corregirImagen(frame, vision);
gris = im2double(rgb2gray(frame));
opc = vision.SEGMENTACION;
opc.ROI = vision.roiMask;
seg = segmentarPorAristas(frame, opc);

nR = numel(seg.regiones);
poligonos = cell(1, nR); rellenos = zeros(1, nR);
for k = 1:nR
    [poligonos{k}, rellenos(k)] = poligonoDeRegion(seg.regiones(k));
end
iC = find(strcmp({seg.regiones.tipo}, 'casilla') & ~cellfun(@isempty, poligonos));
if ~isempty(iC) && ~isempty(seg.esquinasTablero)
    [poligonos(iC), seg.expansionCasillaPx] = ajustarCasillas(poligonos(iC), seg.esquinasTablero);
end

det = plantillaDeteccion();
idxRegDet = zeros(1, 0);
for k = 1:nR
    r = seg.regiones(k);
    Vpx = poligonos{k}; relleno = rellenos(k);
    if isempty(Vpx)
        continue;
    end
    Vmm = vision.pixelAMesa(Vpx);
    c = clasificarPorAristas(Vmm, vision.TOL_ARISTA, vision.TOL_ANGULO);
    if relleno < vision.RELLENO_MIN || relleno > vision.RELLENO_MAX
        c.clase = 'desconocido';
        c.detalle = sprintf('el polígono no cubre bien la mancha (%.0f %%)', 100 * relleno);
    end
    if ~isequal(c.V, Vmm)
        Vpx = flipud(Vpx);
    end
    centro = centroidePoligono(c.V);

    yaw = NaN; quiral = 0;
    switch c.clase
        case 'triangulo', yaw = orientacionPieza(c.V, 'triangulo');
        case 'cuadrado', yaw = orientacionPieza(c.V, 'cuadrado');
        case 'rombo'
            yaw = orientacionPieza(c.V, 'paralelogramo');
            quiral = quiralidadParalelogramo(c.V);
    end

    [agarrePx, tieneCirculo] = centroCirculoBlanco(gris, r.mascaraCompleta, ...
        r.centroide, vision.AREA_CIRCULO_PX, vision.UMBRAL_BLANCO_GRIS);
    tipoDet = r.tipo;
    if strcmp(r.tipo, 'pieza')
        xy = vision.pixelAMesa(agarrePx);
    else
        if tieneCirculo
            tipoDet = 'colocada';
            xy = vision.pixelAMesa(agarrePx);
        else
            tipoDet = 'casilla';
            agarrePx = r.centroide;
            xy = centro;
        end
    end

    d = plantillaDeteccion();
    d(1).id = numel(det) + 1;
    d.clase = c.clase; d.tipo = tipoDet;
    d.x = xy(1); d.y = xy(2); d.cx = centro(1); d.cy = centro(2);
    d.V = c.V; d.Vpx = Vpx; d.agarrePx = agarrePx; d.aristas = c.aristas;
    d.angulos = c.angulos; d.area = c.area; d.medida = c.medida; d.yaw = yaw;
    d.quiral = quiral; d.circulo = tieneCirculo; d.relleno = relleno;
    d.subtipo = ''; d.nivelGris = NaN;
    d.detalle = c.detalle; d.valido = true; d.motivo = '';
    det(end + 1) = d; %#ok<AGROW>
    idxRegDet(end + 1) = k; %#ok<AGROW>
end

sFijo = NaN;
if isfield(vision, 'sTabFijo') && ~isempty(vision.sTabFijo)
    sFijo = vision.sTabFijo;
end

idxPiezas = find(strcmp({det.tipo}, 'pieza'));
if ~isempty(idxPiezas)
    det(idxPiezas) = agruparTamanos(det(idxPiezas), vision.TOL_GRUPO_TRI, sFijo);
end
idxTablero = find(ismember({det.tipo}, {'casilla', 'colocada'}));
if ~isempty(idxTablero)
    det(idxTablero) = agruparTamanos(det(idxTablero), vision.TOL_GRUPO_TRI, sFijo);
end

[det, seg] = clasificarGrandesPorMascaraGris(gris, seg, det, idxRegDet, vision);
det = validarTangram(det, seg, vision);
[det, seg] = completarTableroDesdeEsquinas(det, seg, gris, vision);
outFrame = dibujarDetecciones(frame, det, seg);
end

%% ------------------------------------------------------------------------------
function [det, seg] = completarTableroDesdeEsquinas(det, seg, gris, vision)
if isempty(seg.esquinasTablero) || ~isequal(size(seg.esquinasTablero), [4, 2])
    return;
end
if isempty(det)
    enTab = det;
else
    enTab = det([det.valido] & ismember({det.tipo}, {'casilla', 'colocada'}));
end
if numel(enTab) >= 7
    return;
end

plantillaA = {
    [0 0; 4 0; 2 2]
    [4 0; 4 4; 2 2]
    [4 4; 2 4; 4 2]
    [1 1; 2 2; 1 3]
    [1 3; 2 4; 0 4]
    [2 2; 3 3; 2 4; 1 3]
    [0 0; 1 1; 1 3; 0 4]};

plantillaB = {
    [0 0; 4 0; 2 2]
    [0 0; 2 2; 0 4]
    [4 4; 2 4; 4 2]
    [3 1; 4 0; 4 2]
    [2 2; 3 3; 1 3]
    [2 2; 3 1; 4 2; 3 3]
    [0 4; 1 3; 3 3; 2 4]};

baseClaves = {'triangulo_grande', 'triangulo_grande', 'triangulo_mediano', ...
    'triangulo_chico', 'triangulo_chico', 'cuadrado', 'rombo'};

Ttab = fitgeotform2d([0 0; 4 0; 4 4; 0 4], seg.esquinasTablero, 'projective');

candidatos = {};
for pIdx = 1:2
    baseF = plantillaA;
    if pIdx == 2, baseF = plantillaB; end
    for s = 1:8
        espejo = s > 4;
        rot = mod(s - 1, 4);
        candPx = cell(1, 7);
        for j = 1:7
            U = baseF{j};
            if espejo
                U(:, 1) = 4 - U(:, 1);
            end
            for r = 1:rot
                U = [4 - U(:, 2), U(:, 1)];
            end
            candPx{j} = transformPointsForward(Ttab, U);
        end
        candidatos{end + 1} = candPx; %#ok<AGROW>
    end
end

mejorErr = inf;
mejorFormasPx = candidatos{1};
if ~isempty(enTab)
    for cIdx = 1:numel(candidatos)
        candPx = candidatos{cIdx};
        candCenMm = zeros(7, 2);
        for j = 1:7
            candCenMm(j, :) = centroidePoligono(vision.pixelAMesa(candPx{j}));
        end
        err = 0;
        for k = 1:numel(enTab)
            idxM = find(strcmp(baseClaves, enTab(k).clave));
            if isempty(idxM)
                err = err + 50;
            else
                dists = vecnorm(candCenMm(idxM, :) - [enTab(k).cx, enTab(k).cy], 2, 2);
                err = err + min(dists);
            end
        end
        if err < mejorErr
            mejorErr = err;
            mejorFormasPx = candPx;
        end
    end
end

[filas, cols] = size(gris);
eroPx = 4;
if isfield(vision, 'EROSION_MASCARA_GRANDE_PX'), eroPx = vision.EROSION_MASCARA_GRANDE_PX; end
umbralBlanco = 0.65;
if isfield(vision, 'UMBRAL_BLANCO_GRIS'), umbralBlanco = vision.UMBRAL_BLANCO_GRIS; end

for j = 1:7
    Vpx = mejorFormasPx{j};
    Vmm = vision.pixelAMesa(Vpx);
    c = clasificarPorAristas(Vmm, vision.TOL_ARISTA, vision.TOL_ANGULO);
    if ~isequal(c.V, Vmm)
        Vpx = flipud(Vpx);
    end
    centro = centroidePoligono(c.V);

    yaExiste = false;
    for k = 1:numel(enTab)
        if strcmp(enTab(k).clave, baseClaves{j}) && norm([enTab(k).cx, enTab(k).cy] - centro) < 18
            yaExiste = true;
            break;
        end
    end
    if yaExiste
        continue;
    end

    mSlot = poly2mask(Vpx(:, 1), Vpx(:, 2), filas, cols);
    [agarrePx, tieneCirculo] = centroCirculoBlanco(gris, mSlot, mean(Vpx, 1), ...
        vision.AREA_CIRCULO_PX, vision.UMBRAL_BLANCO_GRIS);

    yaw = NaN; quiral = 0;
    switch c.clase
        case 'triangulo', yaw = orientacionPieza(c.V, 'triangulo');
        case 'cuadrado', yaw = orientacionPieza(c.V, 'cuadrado');
        case 'rombo'
            yaw = orientacionPieza(c.V, 'paralelogramo');
            quiral = quiralidadParalelogramo(c.V);
    end

    partesClave = strsplit(baseClaves{j}, '_');
    if numel(partesClave) >= 2
        tam = partesClave{2};
    else
        tam = baseClaves{j};
    end

    d = plantillaDeteccion();
    d(1).id = numel(det) + 1;
    d.clase = c.clase;
    d.grupo = '';
    d.tamano = tam;
    d.clave = baseClaves{j};
    d.subtipo = '';
    d.nivelGris = NaN;
    if tieneCirculo
        d.tipo = 'colocada';
        xy = vision.pixelAMesa(agarrePx);
    else
        d.tipo = 'casilla';
        agarrePx = mean(Vpx, 1);
        xy = centro;
    end
    d.x = xy(1); d.y = xy(2); d.cx = centro(1); d.cy = centro(2);
    d.V = c.V; d.Vpx = Vpx; d.agarrePx = agarrePx; d.aristas = c.aristas;
    d.angulos = c.angulos; d.area = c.area; d.medida = c.medida; d.yaw = yaw;
    d.quiral = quiral; d.circulo = tieneCirculo; d.relleno = 1.0;
    d.detalle = 'reconstruida desde esquinas del tablero';
    d.valido = true; d.motivo = '';

    if strcmp(d.clave, 'triangulo_grande')
        mInt = imerode(mSlot, strel('disk', eroPx)) & (gris < umbralBlanco);
        if any(mInt(:))
            seg.mascaraGrandesGris = seg.mascaraGrandesGris | mInt;
            d.nivelGris = median(gris(mInt));
        end
        if ~isempty(det)
            otrosG = det([det.valido] & strcmp({det.clave}, 'triangulo_grande') & ...
                ismember({det.tipo}, {'casilla', 'colocada'}));
            if any(strcmp({otrosG.subtipo}, 'azul'))
                d.subtipo = 'rojo';
            elseif any(strcmp({otrosG.subtipo}, 'rojo'))
                d.subtipo = 'azul';
            elseif isfinite(d.nivelGris)
                d.subtipo = asignarPorReferencia(d.nivelGris, NaN, NaN, vision);
            end
        elseif isfinite(d.nivelGris)
            d.subtipo = asignarPorReferencia(d.nivelGris, NaN, NaN, vision);
        end
    end

    det(end + 1) = d; %#ok<AGROW>
end
end

%% ------------------------------------------------------------------------------
function [det, seg] = clasificarGrandesPorMascaraGris(gris, seg, det, idxRegDet, vision)
% Máscara en escala de grises SOLO para triangulo_grande (segmentado por aristas y
% validado por escala) para diferenciar el triángulo grande azul del rojo.
[filas, cols] = size(gris);
seg.mascaraGrandesGris = false(filas, cols);
if isempty(det)
    return;
end

eroPx = 4;
if isfield(vision, 'EROSION_MASCARA_GRANDE_PX')
    eroPx = vision.EROSION_MASCARA_GRANDE_PX;
end
umbralBlanco = 0.65;
if isfield(vision, 'UMBRAL_BLANCO_GRIS')
    umbralBlanco = vision.UMBRAL_BLANCO_GRIS;
end

idxG = find(strcmp({det.clave}, 'triangulo_grande'));
for k = idxG
    m = seg.regiones(idxRegDet(k)).mascaraCompleta;
    % Excluir borde negro exterior (erosión) y círculo blanco de agarre (gris < umbralBlanco)
    mInt = imerode(m, strel('disk', eroPx)) & (gris < umbralBlanco);
    if nnz(mInt) < 20
        mInt = m & (gris < umbralBlanco);
    end
    if any(mInt(:))
        seg.mascaraGrandesGris = seg.mascaraGrandesGris | mInt;
        det(k).nivelGris = median(gris(mInt));
    end
end

grisAzulRef = NaN;
grisRojoRef = NaN;
if isfield(vision, 'grisGrandeAzul'), grisAzulRef = vision.grisGrandeAzul; end
if isfield(vision, 'grisGrandeRojo'), grisRojoRef = vision.grisGrandeRojo; end

% Casillas / piezas ya colocadas en el tablero
iTabG = idxG(ismember({det(idxG).tipo}, {'casilla', 'colocada'}) & isfinite([det(idxG).nivelGris]));
if numel(iTabG) >= 2
    [~, ord] = sort([det(iTabG).nivelGris], 'descend');
    det(iTabG(ord(1))).subtipo = 'azul';
    det(iTabG(ord(2))).subtipo = 'rojo';
    grisAzulRef = det(iTabG(ord(1))).nivelGris;
    grisRojoRef = det(iTabG(ord(2))).nivelGris;
    for extra = ord(3:end)
        det(iTabG(extra)).subtipo = asignarPorReferencia(det(iTabG(extra)).nivelGris, grisAzulRef, grisRojoRef, vision);
    end
elseif numel(iTabG) == 1
    det(iTabG(1)).subtipo = asignarPorReferencia(det(iTabG(1)).nivelGris, grisAzulRef, grisRojoRef, vision);
end

% Piezas sueltas fuera del tablero
iPzG = idxG(strcmp({det(idxG).tipo}, 'pieza') & isfinite([det(idxG).nivelGris]));
if numel(iPzG) >= 2
    [~, ord] = sort([det(iPzG).nivelGris], 'descend');
    det(iPzG(ord(1))).subtipo = 'azul';
    det(iPzG(ord(2))).subtipo = 'rojo';
    for extra = ord(3:end)
        det(iPzG(extra)).subtipo = asignarPorReferencia(det(iPzG(extra)).nivelGris, grisAzulRef, grisRojoRef, vision);
    end
elseif numel(iPzG) == 1
    det(iPzG(1)).subtipo = asignarPorReferencia(det(iPzG(1)).nivelGris, grisAzulRef, grisRojoRef, vision);
end
end

function st = asignarPorReferencia(valGris, grisAzul, grisRojo, vision)
if isfinite(grisAzul) && isfinite(grisRojo)
    if abs(valGris - grisAzul) <= abs(valGris - grisRojo)
        st = 'azul';
    else
        st = 'rojo';
    end
else
    umb = 0.39;
    if isfield(vision, 'UMBRAL_GRIS_AZUL_ROJO')
        umb = vision.UMBRAL_GRIS_AZUL_ROJO;
    end
    if valGris >= umb
        st = 'azul';
    else
        st = 'rojo';
    end
end
end

function img = corregirImagen(img, vision)
persistent avisado
if isequal([size(img, 1), size(img, 2)], vision.cameraParams.ImageSize)
    img = undistortImage(img, vision.cameraParams);
elseif isempty(avisado)
    warning(['La foto (%dx%d) no tiene la resolución de la calibración del lente ' ...
        '(%dx%d): se usa sin corregir distorsión.'], size(img, 2), size(img, 1), ...
        vision.cameraParams.ImageSize(2), vision.cameraParams.ImageSize(1));
    avisado = true;
end
if size(img, 3) == 1
    img = repmat(img, 1, 1, 3);
end
end

function d = plantillaDeteccion()
d = struct('id', {}, 'clase', {}, 'grupo', {}, 'tamano', {}, 'clave', {}, 'subtipo', {}, ...
    'nivelGris', {}, 'tipo', {}, 'x', {}, 'y', {}, 'cx', {}, 'cy', {}, 'V', {}, ...
    'Vpx', {}, 'agarrePx', {}, 'aristas', {}, 'angulos', {}, 'area', {}, ...
    'medida', {}, 'yaw', {}, 'quiral', {}, 'circulo', {}, 'relleno', {}, ...
    'detalle', {}, 'valido', {}, 'motivo', {});
end

function [Vpx, relleno] = poligonoDeRegion(r)
Vpx = []; relleno = 0;
B = bwboundaries(r.imagen, 'noholes');
if isempty(B)
    return;
end
[~, iB] = max(cellfun(@(b) size(b, 1), B));
borde = B{iB}(:, [2 1]) + r.origen;
if size(borde, 1) < 8
    return;
end
try
    h = convhull(borde(:, 1), borde(:, 2));
catch
    return;
end
casco = borde(h(1:end - 1), :);
if size(casco, 1) < 4
    return;
end
i4 = reducirPoligono(casco, 4);
i3 = reducirPoligono(casco, 3);
A4 = polyarea(casco(i4, 1), casco(i4, 2));
A3 = polyarea(casco(i3, 1), casco(i3, 2));
L4 = vecnorm(circshift(casco(i4, :), -1, 1) - casco(i4, :), 2, 2);
if A3 >= 0.88 * A4 || min(L4) < 0.08 * sum(L4)
    V0 = casco(i3, :);
else
    V0 = casco(i4, :);
end
Vpx = refinarVertices(borde, V0);
relleno = polyarea(Vpx(:, 1), Vpx(:, 2)) / r.area;
end

function [p, encontrado] = centroCirculoBlanco(gris, mascara, centroidePx, rangoArea, umbral)
p = centroidePx; encontrado = false;
valores = gris(mascara);
if isempty(valores)
    return;
end
interior = imerode(mascara, strel('disk', 2));
if ~any(interior(:))
    interior = imerode(mascara, strel('disk', 1));
end
t = max(umbral, median(valores) + 0.10);
st = buscarBlobCirculo((gris > t) & interior, rangoArea);
if isempty(st)
    % Respaldo para piezas claras (amarillo): realce local top-hat del círculo blanco
    top = imtophat(gris, strel('disk', 7));
    st = buscarBlobCirculo((top > 0.055) & (gris > 0.65) & interior, rangoArea);
end
if isempty(st)
    return;
end
centros = vertcat(st.Centroid);
[~, i] = min(vecnorm(centros - centroidePx, 2, 2));
p = centros(i, :);
encontrado = true;
end

function st = buscarBlobCirculo(bin, rangoArea)
bin = bwareaopen(bin, rangoArea(1));
st = regionprops(bin, 'Area', 'Centroid', 'Eccentricity');
if isempty(st)
    return;
end
st = st([st.Area] >= rangoArea(1) & [st.Area] <= rangoArea(2) & [st.Eccentricity] < 0.92);
end

function [Vs, d] = ajustarCasillas(Vs, E)
c = mean(E, 1);
LT = zeros(4, 3);
for i = 1:4
    a = E(i, :); b = E(mod(i, 4) + 1, :);
    t = (b - a) / norm(b - a); nn = [-t(2), t(1)];
    if (a - c) * nn' < 0, nn = -nn; end
    LT(i, :) = [nn, nn * a'];
end
lado = mean(vecnorm(circshift(E, -1, 1) - E, 2, 2));
fijas = cell(size(Vs));
for k = 1:numel(Vs)
    V = Vs{k}; n = size(V, 1);
    fijas{k} = nan(n, 3);
    for i = 1:n
        a = V(i, :); b = V(mod(i, n) + 1, :);
        t = (b - a) / norm(b - a);
        m = (a + b) / 2;
        for j = 1:4
            paralela = abs(t * LT(j, 1:2)') < sind(8);
            cerca = abs(LT(j, 1:2) * m' - LT(j, 3)) < max(6, 0.08 * lado);
            if paralela && cerca
                fijas{k}(i, :) = LT(j, :);
            end
        end
    end
end
areaTab = polyarea(E(:, 1), E(:, 2));
suma = @(d) sum(cellfun(@(V, F) polyareaV(expandirPoligono(V, d, F)), Vs, fijas));
lo = 0; hi = 8;
if suma(lo) >= areaTab
    d = 0;
elseif suma(hi) <= areaTab
    d = hi;
else
    for it = 1:30
        d = (lo + hi) / 2;
        if suma(d) < areaTab, lo = d; else, hi = d; end
    end
end
Vs = cellfun(@(V, F) expandirPoligono(V, d, F), Vs, fijas, 'UniformOutput', false);
end

function a = polyareaV(V)
a = polyarea(V(:, 1), V(:, 2));
end

function V = expandirPoligono(V, d, fijas)
n = size(V, 1);
if nargin < 3, fijas = nan(n, 3); end
c = mean(V, 1);
L = zeros(n, 3);
for i = 1:n
    if all(isfinite(fijas(i, :)))
        L(i, :) = fijas(i, :);
        continue;
    end
    a = V(i, :); b = V(mod(i, n) + 1, :);
    t = (b - a) / norm(b - a);
    nn = [-t(2), t(1)];
    if (a - c) * nn' < 0, nn = -nn; end
    L(i, :) = [nn, nn * a' + d];
end
W = V;
for i = 1:n
    j = mod(i - 2, n) + 1;
    M = [L(j, 1:2); L(i, 1:2)];
    if abs(det(M)) > 1e-6
        W(i, :) = (M \ [L(j, 3); L(i, 3)])';
    end
end
V = W;
end

function img = dibujarDetecciones(img, det, seg)
if ~isempty(seg.esquinasTablero)
    img = insertShape(img, 'Polygon', reshape(seg.esquinasTablero', 1, []), ...
        'Color', [255, 0, 255], 'LineWidth', 1);
    for i = 1:4
        img = insertText(img, seg.esquinasTablero(i, :), sprintf('E%d', i), ...
            'FontSize', 10, 'BoxColor', [255, 0, 255], 'TextColor', 'white');
    end
end
for k = 1:numel(det)
    d = det(k);
    if ~d.valido
        img = insertShape(img, 'Polygon', reshape(d.Vpx', 1, []), 'Color', [128, 128, 128], ...
            'LineWidth', 1);
        continue;
    end
    if strcmp(d.tipo, 'pieza')
        color = [0, 255, 0];
    elseif strcmp(d.tipo, 'colocada')
        color = [0, 180, 255];
    else
        color = [255, 255, 0];
    end
    img = insertShape(img, 'Polygon', reshape(d.Vpx', 1, []), 'Color', color, 'LineWidth', 2);
    img = insertMarker(img, d.Vpx, 'circle', 'Color', [255, 0, 0], 'Size', 3);
    nombre = d.tamano;
    if strcmp(d.clase, 'triangulo')
        nombre = sprintf('T-%s', d.tamano);
    end
    if ~isempty(d.subtipo)
        nombre = sprintf('%s(%s)', nombre, d.subtipo);
    end
    if strcmp(d.tipo, 'pieza')
        img = insertMarker(img, d.agarrePx, 'plus', 'Color', [0, 255, 0], 'Size', 7);
        texto = sprintf('%s %.0f,%.0f', nombre, d.x, d.y);
    elseif strcmp(d.tipo, 'colocada')
        img = insertMarker(img, d.agarrePx, 'plus', 'Color', [0, 180, 255], 'Size', 6);
        texto = sprintf('[OK:%s]', nombre);
    else
        texto = sprintf('[%s]', nombre);
    end
    img = insertText(img, max(d.agarrePx - [40, 18], 1), texto, 'TextColor', 'white', ...
        'BoxColor', 'black', 'BoxOpacity', 0.6, 'FontSize', 9);
end
end

function c = centroidePoligono(V)
x = V(:, 1); y = V(:, 2);
xs = circshift(x, -1); ys = circshift(y, -1);
cruz = x .* ys - xs .* y;
A = sum(cruz) / 2;
if abs(A) < eps
    c = mean(V, 1);
    return;
end
c = [sum((x + xs) .* cruz), sum((y + ys) .* cruz)] / (6 * A);
end

function q = quiralidadParalelogramo(Vmm)
bordes = circshift(Vmm, -1, 1) - Vmm;
largos = vecnorm(bordes, 2, 2);
angulos = atan2d(bordes(:, 2), bordes(:, 1));
[~, iL] = max(largos);
iC = mod(iL, 4) + 1;
q = sign(envolver(angulos(iC) - angulos(iL), 180));
if q == 0
    q = 1;
end
end

function yaw = orientacionPieza(Vmm, forma)
bordes = circshift(Vmm, -1, 1) - Vmm;
angulos = atan2(bordes(:, 2), bordes(:, 1));
largos = vecnorm(bordes, 2, 2);
switch forma
    case 'triangulo'
        opuesto = zeros(3, 1);
        for i = 1:3
            opuesto(i) = norm(Vmm(mod(i, 3) + 1, :) - Vmm(mod(i + 1, 3) + 1, :));
        end
        [~, iRecto] = max(opuesto);
        dir = mean(Vmm(setdiff(1:3, iRecto), :), 1) - Vmm(iRecto, :);
        yaw = envolver(atan2d(dir(2), dir(1)), 360);
    case 'cuadrado'
        yaw = envolver(rad2deg(angle(sum(largos .* exp(4i * angulos)))) / 4, 90);
    case 'paralelogramo'
        esLargo = largos >= median(largos);
        yaw = envolver(rad2deg(angle(sum(largos(esLargo) .* exp(2i * angulos(esLargo))))) / 2, 180);
end
end

function a = envolver(a, periodo)
a = mod(a + periodo / 2, periodo) - periodo / 2;
end