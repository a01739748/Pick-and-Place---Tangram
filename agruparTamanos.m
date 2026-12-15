function [det, s] = agruparTamanos(det, tolGrupo, sFijo)
% Junta en un solo grupo los triángulos de medidas casi iguales y les pone tamaño.
% det      : detecciones de UN conjunto (solo piezas sueltas o solo el tablero)
% tolGrupo : diferencia relativa máxima de hipotenusa dentro de un grupo (0.15).
% sFijo    : unidad s fijada en la primera foto (opcional; evita ambigüedad si solo
%            quedan triángulos sueltos cuando el cuadrado/rombo ya están colocados).
if nargin < 2, tolGrupo = 0.15; end
if nargin < 3, sFijo = NaN; end
s = NaN;
if isempty(det)
    return;
end
clases = {det.clase};

% --- Grupos de triángulos por hipotenusa ---
iT = find(strcmp(clases, 'triangulo'));
[h, orden] = sort([det(iT).medida], 'descend');
iT = iT(orden);
g = 0; medioGrupo = Inf; miembros = [];
for k = 1:numel(iT)
    if h(k) < medioGrupo / (1 + tolGrupo) % empieza un grupo nuevo
        g = g + 1;
        miembros = [];
    end
    miembros(end + 1) = h(k); %#ok<AGROW>
    medioGrupo = mean(miembros);
    det(iT(k)).grupo = sprintf('T%d', g);
end

% --- Unidad s: fijada si viene de la primera foto; si no, del cuadrado/rombo válido o área total ---
if isfinite(sFijo) && sFijo > 0
    s = sFijo;
else
    cand = [det(strcmp(clases, 'cuadrado')).medida, det(strcmp(clases, 'rombo')).medida];
    % Descartar ruido diminuto (< 20 mm) o incoherente con el triángulo más grande
    cand = cand(cand >= 20);
    if ~isempty(iT)
        sEst = h(1) / (2 * sqrt(2));
        candValid = cand(cand >= 0.65 * sEst & cand <= 1.55 * sEst);
        if ~isempty(candValid)
            cand = candValid;
        end
    end
    if ~isempty(cand)
        s = median(cand);
    elseif numel(det) == 7
        s = sqrt(sum([det.area]) / 8); % el tangram completo mide 8 s^2
    end
end

% Sin cuadrado ni rombo ni sFijo: se supone que el grupo más grande son los triángulos grandes
if isnan(s) && ~isempty(iT)
    s = h(1) / (2 * sqrt(2));
    warning('Sin cuadrado ni rombo para medir la unidad: se supone que T1 son los triángulos grandes.');
end

% --- Tamaño de cada triángulo: hipotenusa / s = sqrt(2) chico, 2 mediano, 2 sqrt(2) grande ---
nombres = {'chico', 'mediano', 'grande'};
razones = [sqrt(2), 2, 2 * sqrt(2)];
for k = 1:numel(det)
    switch det(k).clase
        case 'triangulo'
            [err, j] = min(abs(log(det(k).medida / s ./ razones)));
            if err < log(1.2)
                det(k).tamano = nombres{j};
            else
                det(k).tamano = det(k).grupo;
            end
            det(k).clave = ['triangulo_', det(k).tamano];
        case {'cuadrado', 'rombo'}
            det(k).tamano = det(k).clase;
            det(k).clave = det(k).clase;
        otherwise
            det(k).tamano = '';
            det(k).clave = 'desconocido';
    end
end
end