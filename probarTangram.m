function codigo = probarTangram(modo, archivoCalibracion)
% Ejecuta pruebas del algoritmo con fotos o escenas de prueba y guarda un reporte
if nargin < 1 || isempty(modo), modo = 'todo'; end
if nargin < 2, archivoCalibracion = ''; end
modo = char(modo);

salida = fullfile(pwd, 'resultados_tangram');
if ~exist(salida, 'dir'), mkdir(salida); end
archivoReporte = fullfile(salida, sprintf('reporte_%s.txt', ...
    char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'))));
fid = fopen(archivoReporte, 'w', 'n', 'UTF-8');
limpiar = onCleanup(@() fclose(fid));
log = @(varargin) escribir(fid, varargin{:});

if isempty(archivoCalibracion) && exist(fullfile(pwd, 'calibracion_tablero.mat'), 'file') == 2
    archivoCalibracion = fullfile(pwd, 'calibracion_tablero.mat');
end
codigo = 0;
try
    log('=== Prueba del algoritmo del tangram (%s) ===\n', char(datetime('now')));
    switch lower(modo)
        case 'autoprueba'
            codigo = ~pruebasAlgoritmo(log, salida);
        case 'todo'
            okA = pruebasAlgoritmo(log, salida);
            okF = probarFoto(fotoIncluida(), archivoCalibracion, salida, log);
            codigo = ~(okA && okF);
        case 'raspberry'
            r = credencialesRaspberry();
            log('Pidiendo foto a %s ...\n', r.urlCamara);
            img = snapshot(CamaraHTTP(r.urlCamara));
            archivo = fullfile(salida, sprintf('foto_%s.png', char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'))));
            imwrite(img, archivo);
            codigo = ~probarFoto(archivo, archivoCalibracion, salida, log);
        otherwise
            codigo = ~probarFoto(modo, archivoCalibracion, salida, log);
    end
catch ME
    log('\nERROR: %s\n', ME.message);
    for k = 1:numel(ME.stack)
        log('   en %s (linea %d)\n', ME.stack(k).name, ME.stack(k).line);
    end
    codigo = 1;
end
log('\nResultado: %s\nReporte: %s\n', ternario(codigo == 0, 'OK', 'CON FALLAS'), archivoReporte);
codigo = double(codigo);
end

function ok = probarFoto(archivoFoto, archivoCalibracion, salida, log)
log('\n--- Foto: %s ---\n', archivoFoto);
cfg = configTangram();
vision = inicializarVision(archivoCalibracion);
log('Calibracion: %s (%s)\n', vision.calibracion.metodo, vision.calibracion.fecha);
img = imread(archivoFoto);
if size(img, 3) == 1, img = repmat(img, 1, 1, 3); end
if ~isequal([size(img, 1), size(img, 2)], vision.tamImagen)
    log('AVISO: la foto es %dx%d y la calibracion se hizo con %dx%d.\n', ...
        size(img, 2), size(img, 1), vision.tamImagen(2), vision.tamImagen(1));
end

t0 = tic;
[det, outFrame] = detectarPiezas(img, vision);
log('Deteccion en %.2f s\n\n', toc(t0));
log('%-4s %-8s %-18s %-6s %8s  %-24s %s\n', 'id', 'tipo', 'clave', 'valido', 'area', 'aristas (mm)', 'motivo');
for d = det
    log('%-4d %-8s %-18s %-6s %8.0f  %-24s %s\n', d.id, d.tipo, d.clave, mat2str(d.valido), ...
        d.area, mat2str(round(d.aristas)), d.motivo);
end
v = det([det.valido]);
piezas = v(strcmp({v.tipo}, 'pieza'));
casillas = v(strcmp({v.tipo}, 'casilla'));
log('\nPiezas validas: %d / 7 | casillas: %d / 7\n', numel(piezas), numel(casillas));

[cola, info] = emparejarConTablero(piezas, casillas, cfg);
ok = numel(casillas) == 7 && ~isempty(cola);
[~, nombre] = fileparts(archivoFoto);
if ~isempty(cola)
    log('Escala del tablero proyectado k = %.3f | desplazamiento (%.0f, %.0f) mm\n\n', ...
        info.k, cfg.DESPLAZAMIENTO_MM);
    log('%-3s %-18s %9s %9s %9s %8s %8s   %-22s %-22s\n', '#', 'pieza', 'A_casilla', ...
        'A_destino', 'A_pieza', 'err_v', 'giro', 'tomar (X, Y)', 'soltar (X, Y)');
    for p = cola
        log('%-3d %-18s %9.0f %9.0f %9.0f %8.1f %8.1f   (%7.1f, %7.1f)       (%7.1f, %7.1f)  %s\n', ...
            p.orden, p.clave, p.areaCasilla, p.areaDestino, p.areaPieza, p.rmsVertices, ...
            p.dYaw, p.agarre, p.soltar, ternario(p.ok, '', ['NO: ' p.motivo]));
    end
    T = table([cola.orden]', string({cola.clave})', reshape([cola.agarre], 2, [])', ...
        reshape([cola.soltar], 2, [])', [cola.dYaw]', [cola.rmsVertices]', [cola.ok]', ...
        'VariableNames', {'orden', 'pieza', 'tomar_xy', 'soltar_xy', 'giro', 'error_vertices', 'ok'});
    writetable(splitvars(T), fullfile(salida, ['cola_' nombre '.csv']));
    outFrame = dibujarPlanLocal(outFrame, vision, cola, info);
end
imwrite(outFrame, fullfile(salida, ['plan_' nombre '.png']));
log('Imagen del plan: %s\n', fullfile(salida, ['plan_' nombre '.png']));
end

function img = dibujarPlanLocal(img, vision, cola, info)
if isfield(info, 'casillasProyectadas') && ~isempty(info.casillasProyectadas)
    for c = 1:numel(info.casillasProyectadas)
        Vp = vision.mesaAPixel(info.casillasProyectadas{c});
        img = insertShape(img, 'Polygon', reshape(Vp', 1, []), 'Color', [255, 0, 255], 'LineWidth', 1);
    end
end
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

function f = fotoIncluida()
f = fullfile(fileparts(mfilename('fullpath')), 'foto_prueba.jpeg');
end

function escribir(fid, varargin)
fprintf(varargin{:});
fprintf(fid, varargin{:});
end

function s = ternario(c, a, b)
if c, s = a; else, s = b; end
end
