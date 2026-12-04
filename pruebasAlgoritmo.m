function ok = pruebasAlgoritmo(log, carpetaSalida)
% Corre pruebas automaticas de clasificacion, ajuste y escenas simuladas
if nargin < 1 || isempty(log), log = @(varargin) fprintf(varargin{:}); end
if nargin < 2, carpetaSalida = ''; end
rng(7);
res = {};

[formas, claves] = tangramEstandar();

log('\n--- A. Clasificacion por aristas ---\n');
vision = parametrosBase();
U = 25;
for i = 1:7
    V = U * formas{i};
    c = clasificarPorAristas(V, vision.TOL_ARISTA, vision.TOL_ANGULO);
    esperada = strtok(claves{i}, '_');
    res(end + 1, :) = {sprintf('clase %s', claves{i}), strcmp(c.clase, esperada), c.clase}; %#ok<AGROW>
end
det = detSimple({[0 0; 60 0; 60 30; 0 30]}, vision);
det = validarTangram(det, struct('esquinasTablero', []), vision);
res(end + 1, :) = {'rectangulo rechazado', ~det(1).valido, det(1).motivo};
det = detSimple({[0 0; 80 0; 0 30]}, vision);
det = validarTangram(det, struct('esquinasTablero', []), vision);
res(end + 1, :) = {'triangulo escaleno rechazado', ~det(1).valido, det(1).motivo};

log('--- B. Ajuste vertice por vertice ---\n');
for i = 1:7
    P = U * formas{i};
    th = 360 * rand - 180;
    R = [cosd(th), -sind(th); sind(th), cosd(th)];
    Q = (R * P')' + [200 * rand, 200 * rand];
    Q = circshift(Q, randi(size(Q, 1)) - 1, 1);
    aj = ajusteRigido(P, Q);
    okB = aj.rms < 1e-6 && aj.errAristas < 1e-6;
    res(end + 1, :) = {sprintf('ajuste %s (giro %.0f°)', claves{i}, th), okB, ...
        sprintf('error %.1e mm, giro calculado %.1f°', aj.rms, aj.theta)}; %#ok<AGROW>
end
P = U * formas{7};
Q = [P(:, 1), -P(:, 2)];
aj = ajusteRigido(P, Q);
res(end + 1, :) = {'rombo volteado detectado', aj.rms > 5, sprintf('error %.1f mm', aj.rms)};

log('--- C. Escenas sinteticas (deteccion completa) ---\n');
for escena = 1:3
    conDistractores = escena >= 2;
    [img, verdad, visionS] = escenaSintetica(formas, claves, conDistractores, vision);
    cfg = configTangram();
    cfg.LIMITES.x = [-1000, 2000];  cfg.LIMITES.y = [-2000, 2000];
    [det, out] = detectarPiezas(img, visionS);
    v = det([det.valido]);
    piezas = v(strcmp({v.tipo}, 'pieza'));
    casillas = v(strcmp({v.tipo}, 'casilla'));
    nombre = sprintf('escena %d%s', escena, ternario(conDistractores, ' (con distractores)', ''));
    res(end + 1, :) = {[nombre ': 7 piezas validas'], numel(piezas) == 7, ...
        sprintf('%d validas de %d detectadas', numel(piezas), nnz(strcmp({det.tipo}, 'pieza')))}; %#ok<AGROW>
    res(end + 1, :) = {[nombre ': 7 casillas'], numel(casillas) == 7, sprintf('%d', numel(casillas))}; %#ok<AGROW>
    if conDistractores
        nDescartes = nnz(~[det.valido]);
        res(end + 1, :) = {[nombre ': distractores descartados'], nDescartes >= 1 && numel(piezas) == 7, ...
            sprintf('%d descartados', nDescartes)}; %#ok<AGROW>
    end
    [cola, info] = emparejarConTablero(piezas, casillas, cfg);
    res(end + 1, :) = {[nombre ': escala del tablero'], abs(info.k - verdad.k) < 0.03, ...
        sprintf('k calculada %.3f, real %.3f', info.k, verdad.k)}; %#ok<AGROW>

    errMax = 0;  errAg = 0;  clavesOk = true;  peor = '';
    centro = verdad.centroTablero;
    for p = cola
        dP = piezas([piezas.id] == p.idPieza);
        dC = casillas([casillas.id] == p.idCasilla);
        [~, iP] = min(vecnorm(verdad.centrosPiezas - [dP.cx, dP.cy], 2, 2));
        [~, iC] = min(vecnorm(verdad.centrosCasillas - [dC.cx, dC.cy], 2, 2));
        clavesOk = clavesOk && strcmp(claves{iP}, p.clave) && strcmp(claves{iC}, p.clave);
        Qp = centro + verdad.k * (verdad.casillas{iC} - centro) + cfg.DESPLAZAMIENTO_MM;
        Pt = (p.R * verdad.piezas{iP}')' + p.t;
        D = sqrt((Pt(:, 1) - Qp(:, 1)').^2 + (Pt(:, 2) - Qp(:, 2)').^2);
        e = max(min(D, [], 2));
        if e > errMax, errMax = e;  peor = p.clave; end
        errAg = max(errAg, norm(p.agarre - verdad.agarres(iP, :)));
    end
    res(end + 1, :) = {[nombre ': pieza correcta en cada casilla'], clavesOk && numel(cola) == 7, ...
        sprintf('%d en la cola', numel(cola))}; %#ok<AGROW>
    res(end + 1, :) = {[nombre ': vertices sobre la casilla'], errMax < 3, ...
        sprintf('error maximo %.2f mm (%s)', errMax, peor)}; %#ok<AGROW>
    res(end + 1, :) = {[nombre ': punto de agarre'], errAg < 1.5, ...
        sprintf('error maximo %.2f mm', errAg)}; %#ok<AGROW>
    if ~isempty(carpetaSalida)
        for p = cola
            out = insertShape(out, 'Polygon', reshape(visionS.mesaAPixel(p.Vcolocada)', 1, []), ...
                'Color', [0, 255, 255], 'LineWidth', 2);
        end
        imwrite(out, fullfile(carpetaSalida, sprintf('autoprueba_escena%d.png', escena)));
    end
end

ok = all([res{:, 2}]);
log('\n%-52s %-6s %s\n', 'prueba', 'ok', 'detalle');
for k = 1:size(res, 1)
    log('%-52s %-6s %s\n', res{k, 1}, ternario(res{k, 2}, 'OK', 'FALLA'), res{k, 3});
end
log('\nPruebas automaticas: %d de %d OK\n', nnz([res{:, 2}]), size(res, 1));
end

function [formas, claves] = tangramEstandar()
formas = {
    [0 0; 4 0; 2 2]
    [0 0; 2 2; 0 4]
    [4 4; 2 4; 4 2]
    [3 1; 4 0; 4 2]
    [2 2; 3 3; 1 3]
    [2 2; 3 1; 4 2; 3 3]
    [0 4; 1 3; 3 3; 2 4]};
claves = {'triangulo_grande', 'triangulo_grande', 'triangulo_mediano', 'triangulo_chico', ...
    'triangulo_chico', 'cuadrado', 'rombo'};
end

function vision = parametrosBase()
vision.AREA_CIRCULO_PX = [15, 400];
vision.UMBRAL_BLANCO_GRIS = 0.75;
vision.TOL_ARISTA = 0.12;  vision.TOL_ANGULO = 12;  vision.TOL_GRUPO_TRI = 0.15;
vision.RELLENO_MIN = 0.85;  vision.RELLENO_MAX = 1.15;
vision.VALIDACION = struct('TOL_ARISTA', 0.15, 'TOL_ANGULO', 12, 'TOL_TAMANO', 0.25);
vision.SEGMENTACION = struct('CANNY_UMBRALES', [0.04, 0.12], 'CANNY_SIGMA', 1.2, ...
    'EXPANSION_CASILLA_PX', 2);
vision.yawRegla = 0;
end

function det = detSimple(polis, vision)
det = struct('id', {}, 'clase', {}, 'grupo', {}, 'tamano', {}, 'clave', {}, 'tipo', {}, ...
    'area', {}, 'aristas', {}, 'angulos', {}, 'medida', {}, 'circulo', {}, 'detalle', {}, ...
    'valido', {}, 'motivo', {});
for k = 1:numel(polis)
    c = clasificarPorAristas(polis{k}, vision.TOL_ARISTA, vision.TOL_ANGULO);
    det(k).id = k;  det(k).clase = c.clase;  det(k).tipo = 'pieza';  det(k).area = c.area;
    det(k).aristas = c.aristas;  det(k).angulos = c.angulos;  det(k).medida = c.medida;
    det(k).circulo = true;  det(k).detalle = c.detalle;  det(k).grupo = '';
end
det = agruparTamanos(det, vision.TOL_GRUPO_TRI);
end

function [img, verdad, vision] = escenaSintetica(formas, claves, conDistractores, vision)
% Arma una escena de prueba con tablero, piezas y opcionalmente cosas que estorban
H = 700;  W = 1000;  E = 0.7;
aMM = @(px) [100 + E * px(:, 2), -350 + E * px(:, 1)];
aPX = @(mm) [(mm(:, 2) + 350) / E, (mm(:, 1) - 100) / E];
U = 25;
escalaPiezas = 1.06;

fondo = 0.55 + 0.04 * imgaussfilt(randn(H, W), 6) * 6;
img = fondo;

thB = 8 * rand - 4;
RB = [cosd(thB), -sind(thB); sind(thB), cosd(thB)];
origenB = aMM([70 + 20 * rand, 70 + 20 * rand]);
grises = [0.75, 0.42, 0.62, 0.85, 0.30, 0.55, 0.22];
verdad.casillas = cell(1, 7);
mTab = false(H, W);
for i = 1:7
    Vmm = origenB + (RB * (U * formas{i})')';
    verdad.casillas{i} = Vmm;
    Vpx = aPX(Vmm);
    m = poly2mask(Vpx(:, 1), Vpx(:, 2), H, W);
    img(m) = grises(i);
    mTab = mTab | m;
end
lineas = false(H, W);
for i = 1:7
    Vpx = aPX(verdad.casillas{i});
    lineas = lineas | bwperim(poly2mask(Vpx(:, 1), Vpx(:, 2), H, W));
end
lineas = imdilate(lineas, strel('disk', 1)) | (mTab & ~imerode(mTab, strel('disk', 3)));
img(lineas) = 0.12;
areas = cellfun(@(V) polyarea(V(:, 1), V(:, 2)), verdad.casillas);
cen = cell2mat(cellfun(@centroide, verdad.casillas, 'UniformOutput', false)');
verdad.centroTablero = sum(cen .* areas', 1) / sum(areas);
verdad.centrosCasillas = cen;
verdad.k = escalaPiezas;

celdas = [430 130; 620 130; 810 130; 430 340; 620 340; 810 340; 430 550; 620 550; 810 550; 150 520];
celdas = celdas(randperm(size(celdas, 1), 7), :) + 20 * (rand(7, 2) - 0.5);
verdad.piezas = cell(1, 7);
verdad.agarres = zeros(7, 2);
verdad.centrosPiezas = zeros(7, 2);
for i = 1:7
    P = U * escalaPiezas * formas{i};
    P = P - centroide(P);
    th = 360 * rand;
    Vmm = aMM(celdas(i, :)) + ([cosd(th), -sind(th); sind(th), cosd(th)] * P')';
    verdad.piezas{i} = Vmm;
    verdad.centrosPiezas(i, :) = centroide(Vmm);
    verdad.agarres(i, :) = verdad.centrosPiezas(i, :);
    Vpx = aPX(Vmm);
    m = poly2mask(Vpx(:, 1), Vpx(:, 2), H, W);
    img(m) = grises(mod(i + 2, 7) + 1);
    img(m & ~imerode(m, strel('disk', 3))) = 0.12;
    g = aPX(verdad.agarres(i, :));
    [xx, yy] = meshgrid(1:W, 1:H);
    img((xx - g(1)).^2 + (yy - g(2)).^2 <= 5^2) = 0.97;
end

if conDistractores
    t = linspace(0, 1, 400);
    cu = 900 + 60 * sin(5 * t);  cv = 1 + 230 * t;
    cable = false(H, W);
    cable(sub2ind([H, W], round(cv), round(cu))) = true;
    img(imdilate(cable, strel('disk', 4))) = 0.15;
    r = poly2mask([60 140 140 60], [620 620 660 660], H, W);
    img(r) = 0.7;  img(r & ~imerode(r, strel('disk', 3))) = 0.12;
    P = aPX(origenB) + [-140, 300];
    Vc = [P; P + [120, 0]; P + [0, 120]] - [P(1) + 30, 0];
    m = poly2mask(Vc(:, 1), Vc(:, 2), H, W);
    img(m) = 0.6;  img(m & ~imerode(m, strel('disk', 3))) = 0.12;
end

img = imgaussfilt(img, 0.7) + 0.01 * randn(H, W);
img = im2uint8(repmat(min(max(img, 0), 1), 1, 1, 3));

T = fitgeotform2d([0 0; W 0; W H; 0 H], aMM([0 0; W 0; W H; 0 H]), 'projective');
vision.pixelesAMesa = T;
vision.pixelAMesa = @(px) transformPointsForward(T, px);
vision.mesaAPixel = @(xy) transformPointsInverse(T, xy);
vision.tamImagen = [H, W];
vision.roiMask = true(H, W);
vision.cameraParams = struct('ImageSize', [0 0]);
end

function c = centroide(V)
x = V(:, 1);  y = V(:, 2);
xs = circshift(x, -1);  ys = circshift(y, -1);
cr = x .* ys - xs .* y;
A = sum(cr) / 2;
c = [sum((x + xs) .* cr), sum((y + ys) .* cr)] / (6 * A);
end

function s = ternario(c, a, b)
if c, s = a; else, s = b; end
end
