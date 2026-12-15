function [cola, info] = emparejarConTablero(piezas, casillas, cfg, colocadas)
% Asigna cada pieza suelta a una casilla libre del tablero y arma la COLA de colocación.
% - piezas    : piezas sueltas fuera del tablero (con círculo blanco)
% - casillas  : espacios libres dentro del tablero (sin círculo blanco)
% - colocadas : (opcional) casillas que ya tienen una pieza puesta (con círculo blanco)
%
% Las casillas en "colocadas" ya están ocupadas y NO entran en la cola; solo se usan
% junto con "casillas" para mantener fijo el centroide y área total del tablero.
% Para "triangulo_grande", respeta el subtipo ('azul' vs 'rojo') calculado por la
% máscara en escala de grises.
if nargin < 4 || isempty(colocadas)
    colocadas = [];
end

cola = [];
info = struct();
if isempty(piezas) || isempty(casillas)
    if isempty(casillas) && ~isempty(colocadas)
        fprintf('Todas las casillas del tablero ya tienen su pieza colocada.\n');
    else
        warning('Faltan piezas sueltas o casillas libres para emparejar.');
    end
    return;
end

if isempty(colocadas)
    tablero = casillas(:)';
else
    tablero = [casillas(:)', colocadas(:)'];
end

%% Áreas y escala usando el tablero completo (libres + colocadas)
areaTabTotal = sum([tablero.area]);
claves = intersect({piezas.clave}, {casillas.clave});
aP = 0; aC = 0;
for c = claves
    aP = aP + sum([piezas(strcmp({piezas.clave}, c{1})).area]);
    aC = aC + sum([casillas(strcmp({casillas.clave}, c{1})).area]);
end
k = 1;
if cfg.ESCALAR_TABLERO && aC > 0
    k = sqrt(aP / aC);
    if abs(k - 1) < cfg.TOL_ESCALA
        k = 1;
    end
end

% Centro del tablero completo (centroide ponderado por área)
cxy = [[tablero.cx]', [tablero.cy]'];
centro = sum(cxy .* [tablero.area]', 1) / areaTabTotal;
desplazamiento = cfg.DESPLAZAMIENTO_MM;
if isfield(cfg, 'ARMAR_EN_TABLERO') && cfg.ARMAR_EN_TABLERO
    desplazamiento = [0, 0];
end
proyectar = @(V) centro + k * (V - centro) + desplazamiento;

info.k = k;
info.centro = centro;
info.desplazamiento = desplazamiento;
info.areaTablero = areaTabTotal;
info.areaTableroProyectado = k^2 * areaTabTotal;
info.casillasProyectadas = arrayfun(@(c) proyectar(c.V), tablero, 'UniformOutput', false);
fprintf('Área del tablero: %.0f mm^2 (%d libres, %d colocadas) | piezas sueltas compatibles: %.0f mm^2\n', ...
    areaTabTotal, numel(casillas), numel(colocadas), aP);
fprintf('Escala del tablero proyectado: k = %.3f (%s)\n', k, ...
    ternario(k == 1, 'sin escalar', 'las piezas no son del tamaño del tablero impreso'));
if all(desplazamiento == 0)
    fprintf('Se arma directamente sobre el tablero impreso.\n');
else
    fprintf('Desplazamiento del tablero proyectado: (%.0f, %.0f) mm\n', desplazamiento);
end

%% Emparejamiento por clave (y subtipo azul/rojo en triangulo_grande)
pares = zeros(0, 2); % [índice pieza, índice casilla libre]
sinPieza = []; sinCasilla = [];
for c = union({piezas.clave}, {casillas.clave})
    ip = find(strcmp({piezas.clave}, c{1}));
    ic = find(strcmp({casillas.clave}, c{1}));
    if numel(ip) ~= numel(ic)
        warning('"%s": %d pieza(s) suelta(s) y %d casilla(s) libre(s).', c{1}, numel(ip), numel(ic));
    end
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
                pz = piezas(combP(a, j));
                cs = casillas(sel(j));
                dest = proyectar([cs.cx, cs.cy]);
                costo = costo + norm([pz.cx, pz.cy] - dest);
                % Penalización fuerte si se cruzan triangulo_grande azul y rojo
                if strcmp(c{1}, 'triangulo_grande') && ...
                        isfield(pz, 'subtipo') && isfield(cs, 'subtipo') && ...
                        ~isempty(pz.subtipo) && ~isempty(cs.subtipo) && ...
                        ~strcmp(pz.subtipo, cs.subtipo)
                    costo = costo + 1e6;
                end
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

%% Plan de cada par y cola ordenada por área de la casilla (de mayor a menor)
for j = 1:size(pares, 1)
    p = piezas(pares(j, 1));
    c = casillas(pares(j, 2));
    plan = planificarPieza(p, c, proyectar(c.V), cfg);
    if isempty(cola)
        cola = plan;
    else
        cola(end + 1) = plan; %#ok<AGROW>
    end
end
if isempty(cola)
    return;
end
[~, orden] = sort([cola.areaCasilla], 'descend');
cola = cola(orden);
for j = 1:numel(cola)
    cola(j).orden = j;
end

%% Tabla de áreas
etiquetas = strings(numel(cola), 1);
for j = 1:numel(cola)
    if ~isempty(cola(j).subtipo)
        etiquetas(j) = sprintf('%s (%s)', cola(j).clave, cola(j).subtipo);
    else
        etiquetas(j) = string(cola(j).clave);
    end
end
info.tabla = table((1:numel(cola))', etiquetas, [cola.areaCasilla]', ...
    [cola.areaDestino]', [cola.areaPieza]', 100 * [cola.areaPieza]' ./ [cola.areaDestino]', ...
    [cola.rmsVertices]', [cola.dYaw]', ...
    'VariableNames', {'orden', 'pieza', 'area_casilla_mm2', 'area_proyectada_mm2', ...
    'area_pieza_mm2', 'pieza_vs_destino_pct', 'error_vertices_mm', 'giro_grados'});
end

function s = ternario(c, a, b)
if c, s = a; else, s = b; end
end