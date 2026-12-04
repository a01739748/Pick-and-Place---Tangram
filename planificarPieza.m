function plan = planificarPieza(pieza, casilla, Vdestino, cfg)
% Calcula donde agarrar y soltar una pieza para que encaje en la casilla proyectada
aj = ajusteRigido(pieza.V, Vdestino);
g = [pieza.x, pieza.y];

sub = '';
if isfield(pieza, 'subtipo') && ~isempty(pieza.subtipo)
    sub = pieza.subtipo;
end

plan.clave = pieza.clave;
plan.subtipo = sub;
plan.idPieza = pieza.id;
plan.idCasilla = casilla.id;
plan.agarre = g;
plan.soltar = (aj.R * g')' + aj.t;
plan.dYaw = aj.theta;
plan.R = aj.R;
plan.t = aj.t;
plan.yawAgarre = cfg.YAW_AGARRE;
plan.yawSoltar = envolver(cfg.YAW_AGARRE + cfg.SIGNO_YAW * aj.theta, 360);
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
    plan.motivo = 'el rombo esta volteado respecto a su casilla (hay que darle la vuelta a mano)';
elseif aj.rms > cfg.TOL_VERTICE_MM
    warning('%s: los vertices quedan a %.1f mm de la casilla (tolerancia %.1f).', ...
        pieza.clave, aj.rms, cfg.TOL_VERTICE_MM);
end
if ~dentro(plan.agarre, cfg) || ~dentro(plan.soltar, cfg)
    plan.ok = false;
    plan.motivo = 'el punto de agarre o de soltar esta fuera de los limites de seguridad';
end
end

function aj = ajusteRigido(P, Q)
% Busca la rotacion y traslacion que mejor alinea los vertices P con Q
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

function ok = dentro(xy, cfg)
ok = xy(1) >= cfg.LIMITES.x(1) && xy(1) <= cfg.LIMITES.x(2) && ...
    xy(2) >= cfg.LIMITES.y(1) && xy(2) <= cfg.LIMITES.y(2);
end

function a = envolver(a, periodo)
a = mod(a + periodo / 2, periodo) - periodo / 2;
end
