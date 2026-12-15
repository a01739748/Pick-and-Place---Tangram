function [cola, info] = planificarTangram(piezas, casillas, cfg)
% Empareja piezas con casillas, proyecta el tablero y calcula el ajuste rígido vértice a vértice.
cola = [];
info = struct();
if isempty(piezas) || isempty(casillas)
    warning('Faltan piezas o casillas para emparejar.');
    return;
end

areaCas = sum([casillas.area]);
claves = intersect({piezas.clave}, {casillas.clave});
aP = 0; aC = 0;
for c = claves
    aP = aP + sum([piezas(strcmp({piezas.clave}, c{1})).area]);
    aC = aC + sum([casillas(strcmp({casillas.clave}, c{1})).area]);
end

k = 1;
if cfg.ESCALAR_TABLERO && aC > 0
    k = sqrt(aP / aC);
    if abs(k - 1) < cfg.TOL_ESCALA, k = 1; end
end

cxy = [[casillas.cx]', [casillas.cy]'];
centro = sum(cxy .* [casillas.area]', 1) / areaCas;
proyectar = @(V) centro + k * (V - centro) + cfg.DESPLAZAMIENTO_MM;

info.k = k;
info.centro = centro;
info.areaTablero = areaCas;
info.areaTableroProyectado = k^2 * areaCas;
info.casillasProyectadas = arrayfun(@(c) proyectar(c.V), casillas, 'UniformOutput', false);

pares = zeros(0, 2);
sinPieza = []; sinCasilla = [];
for c = union({piezas.clave}, {casillas.clave})
    ip = find(strcmp({piezas.clave}, c{1}));
    ic = find(strcmp({casillas.clave}, c{1}));
    m = min(numel(ip), numel(ic));
    if m == 0
        sinPieza = [sinPieza, ic]; %#ok<AGROW>
        sinCasilla = [sinCasilla, ip]; %#ok<AGROW>
        continue;
    end
    mejor = inf; asign = [];
    combP = nchoosek(ip, m);
    for a = 1:size(combP, 1)
        permC = perms(ic);
        for b = 1:size(permC, 1)
            sel = permC(b, 1:m);
            costo = 0;
            for j = 1:m
                dest = proyectar([casillas(sel(j)).cx, casillas(sel(j)).cy]);
                costo = costo + norm([piezas(combP(a, j)).cx, piezas(combP(a, j)).cy] - dest);
            end
            if costo < mejor
                mejor = costo; asign = [combP(a, :)', sel'];
            end
        end
    end
    pares = [pares; asign]; %#ok<AGROW>
    sinCasilla = [sinCasilla, setdiff(ip, asign(:, 1))']; %#ok<AGROW>
    sinPieza = [sinPieza, setdiff(ic, asign(:, 2))']; %#ok<AGROW>
end
info.piezasSinCasilla = sinCasilla;
info.casillasSinPieza = sinPieza;

for j = 1:size(pares, 1)
    p = piezas(pares(j, 1));
    c = casillas(pares(j, 2));
    plan = planificarPiezaLocal(p, c, proyectar(c.V), cfg);
    if isempty(cola), cola = plan; else, cola(end + 1) = plan; end %#ok<AGROW>
end
if isempty(cola), return; end

[~, orden] = sort([cola.areaCasilla], 'descend');
cola = cola(orden);
for j = 1:numel(cola), cola(j).orden = j; end

info.tabla = table((1:numel(cola))', string({cola.clave})', [cola.areaCasilla]', ...
    [cola.areaDestino]', [cola.areaPieza]', 100 * [cola.areaPieza]' ./ [cola.areaDestino]', ...
    [cola.rmsVertices]', [cola.dYaw]', ...
    'VariableNames', {'orden', 'pieza', 'area_casilla_mm2', 'area_proyectada_mm2', ...
    'area_pieza_mm2', 'pieza_vs_destino_pct', 'error_vertices_mm', 'giro_grados'});
end

function plan = planificarPiezaLocal(pieza, casilla, Vdestino, cfg)
aj = ajusteRigidoLocal(pieza.V, Vdestino);
g = [pieza.x, pieza.y];
plan.clave = pieza.clave;
plan.idPieza = pieza.id;
plan.idCasilla = casilla.id;
plan.agarre = g;
plan.soltar = (aj.R * g')' + aj.t;
plan.dYaw = aj.theta;
plan.R = aj.R;
plan.t = aj.t;
plan.yawAgarre = cfg.YAW_AGARRE;
plan.yawSoltar = mod(cfg.YAW_AGARRE + cfg.SIGNO_YAW * aj.theta + 180, 360) - 180;
plan.rmsVertices = aj.rms;
plan.errAristas = aj.errAristas;
plan.Vpieza = pieza.V;
plan.Vdestino = aj.Q;
plan.Vcolocada = aj.Pfit;
plan.areaPieza = pieza.area;
plan.areaCasilla = casilla.area;
plan.areaDestino = polyarea(Vdestino(:, 1), Vdestino(:, 2));
plan.ok = true;
plan.motivo = '';

if strcmp(pieza.clase, 'rombo') && aj.rms > cfg.TOL_VERTICE_MM
    plan.ok = false;
    plan.motivo = 'rombo volteado respecto a su casilla';
end
enLimites = @(xy) xy(1) >= cfg.LIMITES.x(1) && xy(1) <= cfg.LIMITES.x(2) && ...
                  xy(2) >= cfg.LIMITES.y(1) && xy(2) <= cfg.LIMITES.y(2);
if ~enLimites(plan.agarre) || ~enLimites(plan.soltar)
    plan.ok = false;
    plan.motivo = 'punto fuera de límites de seguridad XY';
end
end

function aj = ajusteRigidoLocal(P, Q)
P = antihorario(P);
Q = antihorario(Q);
n = size(P, 1);
LP = vecnorm(circshift(P, -1, 1) - P, 2, 2);
cand = struct('theta', {}, 'R', {}, 't', {}, 'rms', {}, 'errAristas', {}, 'Q', {}, 'corresp', {});
for k = 0:n - 1
    Qk = circshift(Q, -k, 1);
    LQ = vecnorm(circshift(Qk, -1, 1) - Qk, 2, 2);
    eA = sqrt(mean((LP - LQ).^2));
    cP = mean(P, 1); cQ = mean(Qk, 1);
    H = (P - cP)' * (Qk - cQ);
    th = atan2(H(1, 2) - H(2, 1), H(1, 1) + H(2, 2));
    R = [cos(th), -sin(th); sin(th), cos(th)];
    t = cQ - (R * cP')';
    r = sqrt(mean(sum(((R * P')' + t - Qk).^2, 2)));
    cand(end + 1) = struct('theta', rad2deg(th), 'R', R, 't', t, 'rms', r, ...
        'errAristas', eA, 'Q', Qk, 'corresp', mod((0:n - 1) + k, n) + 1); %#ok<AGROW>
end
eMin = min([cand.errAristas]);
porAristas = find([cand.errAristas] <= eMin + max(2.0, 0.05 * mean(LP)));
rMin = min([cand(porAristas).rms]);
empatados = porAristas([cand(porAristas).rms] <= 1.5 * rMin + 1.0);
[~, j] = min(abs([cand(empatados).theta]));
aj = cand(empatados(j));
aj.Pfit = (aj.R * P')' + aj.t;
end

function V = antihorario(V)
x = V(:, 1); y = V(:, 2);
if sum(x .* circshift(y, -1) - circshift(x, -1) .* y) < 0, V = flipud(V); end
end