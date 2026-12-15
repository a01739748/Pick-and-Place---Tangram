function det = validarTangram(det, seg, vision)
% Validador: deja como válidas SOLO las piezas que existen en el tangram y descarta
% cualquier otra cosa (base del robot, cables, lámpara, piezas cortadas en la orilla de
% la foto, reflejos...). Marca det(k).valido = false y escribe el motivo.
%
% Una PIEZA SUELTA es válida si:
%   1. tiene el círculo blanco de agarre,
%   2. su forma es de tangram: triángulo rectángulo isósceles, cuadrado, o rombo
%      (paralelogramo con lados en razón sqrt(2) y ángulos de 45° / 135°),
%   3. su tamaño corresponde a la unidad del tablero (s = lado del tablero / (2 sqrt 2)):
%      chico s^2/2, mediano s^2, grande 2 s^2, cuadrado s^2, rombo s^2,
%   4. cabe en el inventario: 2 grandes, 1 mediano, 2 chicos, 1 cuadrado, 1 rombo
%      (si sobran, se quedan las de mejor ajuste).
% Una CASILLA del tablero (región dentro del cuadrado impreso) debe cumplir 2 y 4.
tol = vision.VALIDACION;
inventario = struct('triangulo_grande', 2, 'triangulo_mediano', 1, 'triangulo_chico', 2, ...
    'cuadrado', 1, 'rombo', 1);
areaRel = struct('triangulo_grande', 2, 'triangulo_mediano', 1, 'triangulo_chico', 0.5, ...
    'cuadrado', 1, 'rombo', 1);                   % en unidades de s^2

% Unidad del tablero (fija si ya se midió en la primera foto: al armar encima del
% tablero, las piezas colocadas lo van tapando y ya no se mide bien)
sTab = NaN;
if isfield(vision, 'sTabFijo') && ~isempty(vision.sTabFijo)
    sTab = vision.sTabFijo;
elseif ~isempty(seg.esquinasTablero)
    Emm = vision.pixelAMesa(seg.esquinasTablero);
    lado = mean(vecnorm(circshift(Emm, -1, 1) - Emm, 2, 2));
    sTab = lado / (2 * sqrt(2));
end

err = inf(1, numel(det));                         % error de forma (para el inventario)
for k = 1:numel(det)
    d = det(k);
    [ok, motivo, e] = formaDeTangram(d, tol);
    if ok && strcmp(d.tipo, 'pieza') && ~d.circulo
        ok = false;  motivo = 'sin círculo blanco de agarre';
    end
    if ok && ~isnan(sTab)
        % Las piezas pueden estar impresas un poco más grandes que el tablero: se
        % acepta hasta TOL_TAMANO de diferencia lineal
        rel = sqrt(d.area / (areaRel.(d.clave) * sTab^2));
        if abs(rel - 1) > tol.TOL_TAMANO
            ok = false;
            motivo = sprintf('tamaño no corresponde al tablero (%.0f %% del esperado)', 100 * rel);
        end
    end
    det(k).valido = ok;
    det(k).motivo = motivo;
    err(k) = e;
end

% Inventario por tipo (piezas y casillas por separado)
for tipo = {'pieza', 'casilla'}
    for clave = fieldnames(inventario)'
        idx = find(strcmp({det.tipo}, tipo{1}) & strcmp({det.clave}, clave{1}) & [det.valido]);
        nMax = inventario.(clave{1});
        if numel(idx) > nMax
            [~, orden] = sort(err(idx));
            for j = idx(orden(nMax + 1:end))
                det(j).valido = false;
                det(j).motivo = sprintf('sobra: el tangram solo tiene %d "%s"', nMax, clave{1});
            end
        end
    end
end
end

function [ok, motivo, e] = formaDeTangram(d, tol)
% ¿La figura tiene la forma exacta de una pieza del tangram? e = error de forma.
ok = false;  motivo = '';  e = inf;
switch d.clase
    case 'triangulo'
        L = sort(d.aristas);
        eIso  = abs(L(1) - L(2)) / mean(L(1:2));
        eHip  = abs(L(3) / mean(L(1:2)) - sqrt(2)) / sqrt(2);
        eAng  = abs(max(d.angulos) - 90) / 90;
        e = eIso + eHip + eAng;
        ok = eIso < tol.TOL_ARISTA && eHip < tol.TOL_ARISTA && abs(max(d.angulos) - 90) < tol.TOL_ANGULO;
        if ~ok, motivo = 'triángulo que no es rectángulo isósceles'; end
    case 'cuadrado'
        e = (max(d.aristas) - min(d.aristas)) / mean(d.aristas) + max(abs(d.angulos - 90)) / 90;
        ok = true;
    case 'rombo'
        L = d.aristas;
        corto = min(mean(L([1 3])), mean(L([2 4])));
        largo = max(mean(L([1 3])), mean(L([2 4])));
        eRaz = abs(largo / corto - sqrt(2)) / sqrt(2);
        eAng = max(abs(sort(d.angulos) - [45 45 135 135]));
        e = eRaz + eAng / 90;
        ok = eRaz < tol.TOL_ARISTA && eAng < tol.TOL_ANGULO;
        if ~ok, motivo = 'paralelogramo sin las medidas del tangram'; end
    otherwise
        motivo = ['forma no reconocida: ' d.detalle];
end
if ok && (isempty(d.clave) || strcmp(d.clave, 'desconocido') || startsWith(d.tamano, 'T'))
    ok = false;
    motivo = 'triángulo de un tamaño que no existe en el tangram';
end
end