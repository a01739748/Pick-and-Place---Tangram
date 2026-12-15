%% Armado completo del tangram con el robot (UFactory Lite 6)
% Trabaja directamente con probar_deteccion.m en un ciclo continuo:
% 1. Toma foto con la webcam USB (en POSE_FOTO) y llama a probar_deteccion.m.
% 2. Las piezas sueltas (círculo blanco fuera del tablero) se emparejan con las
%    casillas libres (sin círculo blanco dentro del tablero). Las piezas ya puestas
%    tienen círculo blanco dentro del tablero ('colocada') y salen de la cola.
% 3. Muestra la siguiente pieza en pantalla y espera Enter para moverla (o 's' para
%    saltar / 'q' para salir). Tras colocarla, vuelve a POSE_FOTO, toma foto nueva,
%    recalcula la cola restante y continúa hasta completar las 7 piezas.
%
% PRIMERO pruébalo con MODO_SIMULACION = true, y luego cámbialo a false.
clear; clc; close all;

cfg = configTangram();
cfg.MODO_SIMULACION = false;       % true: NO mueve el robot, avanza con Enter | false: robot real
cfg.CONFIRMAR_CADA_PIEZA = true;  % pide Enter antes de mover cada pieza

resultado = armarTangram(cfg);

%% Funciones locales
function resultado = armarTangram(cfg)
carpeta = fileparts(mfilename('fullpath'));
if isempty(carpeta), carpeta = pwd; end
carpetaFotos = fullfile(carpeta, '..', 'fotos');
if ~exist(carpetaFotos, 'dir'), mkdir(carpetaFotos); end

reg = [];
if cfg.THINGSPEAK.USAR && (~cfg.MODO_SIMULACION || cfg.THINGSPEAK.ENVIAR_EN_SIMULACION)
    reg = RegistroThingSpeak(credencialesThingSpeak());
    limpiezaTS = onCleanup(@() delete(reg)); %#ok<NASGU>
end

vision = inicializarVision();
if isempty(cfg.FOTO_DE_PRUEBA)
    cam = abrirCamara();
    limpiezaCam = onCleanup(@() clearCamara(cam)); %#ok<NASGU>
else
    cam = CamaraHTTP(cfg.FOTO_DE_PRUEBA);
    fprintf('Usando la foto de prueba %s en lugar de la cámara.\n', cfg.FOTO_DE_PRUEBA);
end
calentarCamara(cam, cfg.CALENTAMIENTO_CAMARA_S);

hFig = figure('Name', 'Armado del tangram', 'NumberTitle', 'off', 'Position', [100 100 1100 700]);
hAx = axes('Parent', hFig);
hImg = imshow(zeros(vision.tamImagen(1), vision.tamImagen(2), 3, 'uint8'), 'Parent', hAx);

%% Robot (a través de la Raspberry)
robot = [];
if ~cfg.MODO_SIMULACION
    robot = RobotRemoto(cfg);
    limpieza = onCleanup(@() detenerRobot(robot)); %#ok<NASGU> % Ctrl+C o error -> /stop
    robot.inicializar();
    e = robot.estado();
    fprintf('Robot listo (%s), posición %s\n', ternario(e.simulado, 'SIMULADO en la Raspberry', ...
        'real'), mat2str(round(e.posicion(:)', 1)));
    irAPose(robot, cfg.POSE_FOTO, cfg);
    robot.pinza('abrir', cfg.ESPERA_PINZA);
end

%% Ciclo completo: detectar con probar_deteccion -> confirmar Enter -> colocar -> repetir
colocadas = [];
procesadas = zeros(0, 2); % [x, y] de piezas simuladas o saltadas para no repetir si no se movieron
paso = 0;

while true
    paso = paso + 1;
    img = capturarFrameFresco(cam);
    [cola, info, det, imgPlan, seg, vision] = probar_deteccion(img, vision, cfg, false);

    if paso == 1
        fprintf('\nPiezas sueltas: %d | Casillas libres: %d | Ya colocadas: %d\n', ...
            numel(info.piezasSueltas), numel(info.casillasLibres), numel(info.yaColocadas));
        noValidos = det(~[det.valido]);
        for d = noValidos
            fprintf('  descartado (%s): %s\n', d.tipo, d.motivo);
        end
        if isempty(cola)
            diagFile = fullfile(carpetaFotos, 'diagnostico_deteccion.png');
            imwrite(imgPlan, diagFile);
            mostrar(hImg, hAx, imgPlan, 'Diagnóstico: no se pudo armar la cola');
            fprintf(2, '\nNo se generó cola de colocación. Diagnóstico guardado en: %s\n', diagFile);
            fprintf(2, 'Causa probable: piezas sueltas=%d, casillas libres=%d, ya colocadas=%d.\n', ...
                numel(info.piezasSueltas), numel(info.casillasLibres), numel(info.yaColocadas));
            if isempty(seg.esquinasTablero)
                fprintf(2, 'No se detectaron las 4 esquinas del tablero. Revisa iluminación o calibración.\n');
            end
            break;
        end
        disp(info.tabla);
        zonaArmado = zonaDeArmado(info);
        avisarEstorbos(info.piezasSueltas, zonaArmado);
        imwrite(imgPlan, fullfile(carpetaFotos, 'plan_tangram.png'));
    end

    % Filtrar piezas ya atendidas en simulación/salto cuya posición física en mesa no cambió
    if ~isempty(cola) && ~isempty(procesadas)
        keep = true(1, numel(cola));
        for k = 1:numel(cola)
            dists = vecnorm(procesadas - cola(k).agarre, 2, 2);
            if any(dists < 12)
                keep(k) = false;
            end
        end
        cola = cola(keep);
    end

    if isempty(cola)
        mostrar(hImg, hAx, imgPlan, 'Tangram terminado: todas las piezas colocadas');
        fprintf('\n=== ¡Tangram completado! No quedan piezas pendientes en la cola. ===\n');
        break;
    end

    plan = cola(1);
    nombrePieza = plan.clave;
    if ~isempty(plan.subtipo)
        nombrePieza = sprintf('%s (%s)', nombrePieza, plan.subtipo);
    end

    fprintf('\n=== Paso %d | Pendientes: %d | Siguiente: %s ===\n', ...
        paso, numel(cola), nombrePieza);
    fprintf('Tomar en (%.1f, %.1f) -> soltar en (%.1f, %.1f), giro %.1f° (error vértices %.1f mm)\n', ...
        plan.agarre, plan.soltar, plan.dYaw, plan.rmsVertices);

    mostrar(hImg, hAx, imgPlan, sprintf('Siguiente (%d pendientes): %s', numel(cola), nombrePieza));

    if ~plan.ok
        warning('%s: %s. Se omite.', nombrePieza, plan.motivo);
        procesadas(end + 1, :) = plan.agarre; %#ok<AGROW>
        continue;
    end

    oA = [cfg.ROLL, cfg.PITCH, plan.yawAgarre];
    oS = [cfg.ROLL, cfg.PITCH, plan.yawSoltar];

    if cfg.MODO_SIMULACION
        registrarPlan(reg, plan, oA, oS, cfg);
        r = lower(strtrim(input('[SIMULACIÓN] Enter = siguiente pieza | q = terminar: ', 's')));
        if strcmp(r, 'q'), break; end
        procesadas(end + 1, :) = plan.agarre; %#ok<AGROW>
        if isempty(colocadas), colocadas = plan; else, colocadas(end + 1) = plan; end %#ok<AGROW>
        continue;
    end

    if cfg.CONFIRMAR_CADA_PIEZA
        r = lower(strtrim(input('Presiona Enter = colocar pieza | s = saltar | q = terminar: ', 's')));
        if strcmp(r, 'q')
            break;
        elseif strcmp(r, 's')
            procesadas(end + 1, :) = plan.agarre; %#ok<AGROW>
            continue;
        end
    end

    registrarPlan(reg, plan, oA, oS, cfg);
    revisarLimites([plan.agarre; plan.soltar], cfg);
    robot.pickAndPlace(plan, oA, oS, cfg);
    irAPose(robot, cfg.POSE_FOTO, cfg);
    if isempty(colocadas), colocadas = plan; else, colocadas(end + 1) = plan; end %#ok<AGROW>
end

%% Verificación final
resultado = table();
if ~isempty(colocadas)
    imgFin = capturarFrameFresco(cam);
    [~, infoFin, detFin, outFin] = probar_deteccion(imgFin, vision, cfg, false);
    mostrar(hImg, hAx, outFin, sprintf('Resultado final: %d/7 piezas en tablero', numel(infoFin.yaColocadas)));
    imwrite(outFin, fullfile(carpetaFotos, 'resultado_tangram.png'));
    vFin = detFin([detFin.valido]);
    resultado = verificar(vFin(ismember({vFin.tipo}, {'pieza', 'colocada'})), colocadas);
    if ~isempty(resultado)
        disp(resultado);
    end
end

if ~isempty(robot)
    robot.pinza('detener', 0);
end
if ~isempty(reg)
    reg.vaciar(cfg.THINGSPEAK.ESPERA_FINAL_MAX_S);
end
end

%% ------------------------------------------------------------------------------
function img = capturarFrameFresco(cam)
% Descarta cuadros del búfer de la webcam para obtener la imagen más reciente
if isa(cam, 'webcam')
    for k = 1:3
        snapshot(cam);
    end
end
img = snapshot(cam);
end

function zona = zonaDeArmado(info)
P = vertcat(info.casillasProyectadas{:});
k = convhull(P(:, 1), P(:, 2));
zona = polybuffer(polyshape(P(k, :)), 10);
end

function avisarEstorbos(piezas, zona)
for p = piezas
    if overlaps(zona, polyshape(p.V))
        warning(['La pieza %s está dentro de la zona de armado: estorbará. Muévela o ' ...
            'cambia cfg.DESPLAZAMIENTO_MM.'], p.clave);
    end
end
end

function res = verificar(detectadas, colocadas)
pieza = strings(0, 1); errV = zeros(0, 1); errG = zeros(0, 1);
for c = colocadas
    cand = detectadas(strcmp({detectadas.clave}, c.clave));
    if isempty(cand)
        continue;
    end
    mejor = inf; g = NaN;
    for p = cand
        aj = ajusteRigido(p.V, c.Vdestino);
        if aj.rms < mejor, mejor = aj.rms; g = aj.theta; end
    end
    pieza(end + 1, 1) = string(c.clave); %#ok<AGROW>
    errV(end + 1, 1) = mejor; %#ok<AGROW>
    errG(end + 1, 1) = abs(g); %#ok<AGROW>
end
res = table(pieza, errV, errG, 'VariableNames', {'pieza', 'error_vertices_mm', 'error_giro_grados'});
end

function registrarPlan(reg, plan, oA, oS, cfg)
if isempty(reg), return; end
codigos = struct('triangulo_grande', 1, 'triangulo_mediano', 2, 'triangulo_chico', 3, ...
    'cuadrado', 4, 'rombo', 5);
id = codigos.(plan.clave);
reg.encolar([plan.agarre, cfg.Z_AGARRE, oA], id, 1, sprintf('%s - agarre', plan.clave));
reg.encolar([plan.soltar, cfg.Z_PLACE, oS], id, 2, sprintf('%s - soltar', plan.clave));
end

function revisarLimites(xy, cfg)
for k = 1:size(xy, 1)
    if ~(xy(k, 1) >= cfg.LIMITES.x(1) && xy(k, 1) <= cfg.LIMITES.x(2) && ...
         xy(k, 2) >= cfg.LIMITES.y(1) && xy(k, 2) <= cfg.LIMITES.y(2))
        error('(%.1f, %.1f) fuera de los límites de seguridad.', xy(k, 1), xy(k, 2));
    end
end
end

function irAPose(robot, p, cfg)
robot.mover(p(1:3), p(4:6), cfg.VEL_TRASLADO, true);
end

function calentarCamara(cam, segundos)
t0 = tic;
while toc(t0) < segundos
    snapshot(cam);
end
end

function mostrar(hImg, hAx, img, titulo)
set(hImg, 'CData', img);
title(hAx, titulo);
drawnow;
end

function detenerRobot(robot)
fprintf('Deteniendo el robot...\n');
try
    robot.stop();
catch ME
    fprintf(2, 'Aviso al detener: %s\n', ME.message);
end
end

function clearCamara(cam) %#ok<INUSD>
clear cam;
end

function s = ternario(c, a, b)
if c, s = a; else, s = b; end
end