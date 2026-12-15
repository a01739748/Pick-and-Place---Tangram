function plan = planificarPieza(pieza, casilla, Vdestino, cfg)
% Plan de una pieza: dónde tomarla (círculo blanco) y dónde soltarla para que sus
% vértices caigan exactamente en los vértices de la casilla ya proyectada (Vdestino).
% pieza    : detección de la pieza suelta (detectarPiezas)
% casilla  : detección de la casilla del tablero (para áreas y nombres)
% Vdestino : vértices de la casilla escalados y desplazados a la zona de armado (mm)
% La pinza sujeta el círculo: al aplicar el giro R y la traslación t de la pieza, el
% círculo termina en R*g + t, y ese es el punto de soltar. La herramienta gira theta.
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
plan.R = aj.R; % giro y traslación de la pieza (mm)
plan.t = aj.t;
plan.yawAgarre = cfg.YAW_AGARRE;
plan.yawSoltar = envolver(cfg.YAW_AGARRE + cfg.SIGNO_YAW * aj.theta, 360);
plan.rmsVertices = aj.rms;       % mm: qué tan bien caen los vértices
plan.errAristas = aj.errAristas; % mm: diferencia de aristas pieza vs casilla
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
    plan.motivo = 'el rombo está volteado respecto a su casilla (hay que darle la vuelta a mano)';
elseif aj.rms > cfg.TOL_VERTICE_MM
    warning('%s: los vértices quedan a %.1f mm de la casilla (tolerancia %.1f).', ...
        pieza.clave, aj.rms, cfg.TOL_VERTICE_MM);
end
if ~dentro(plan.agarre, cfg) || ~dentro(plan.soltar, cfg)
    plan.ok = false;
    plan.motivo = 'el punto de agarre o de soltar está fuera de los límites de seguridad';
end
end

function ok = dentro(xy, cfg)
ok = xy(1) >= cfg.LIMITES.x(1) && xy(1) <= cfg.LIMITES.x(2) && ...
    xy(2) >= cfg.LIMITES.y(1) && xy(2) <= cfg.LIMITES.y(2);
end

function a = envolver(a, periodo)
a = mod(a + periodo / 2, periodo) - periodo / 2;
end