classdef RegistroThingSpeak < handle
% Envía poses a un canal de ThingSpeak sin detener el programa principal.
%
% ThingSpeak (cuenta gratuita) acepta una escritura cada 15 s por canal. Las poses se
% ponen en una cola con encolar() y un timer de MATLAB las manda de una en una,
% respetando ese intervalo. El timer corre mientras el programa principal está en
% pause() o drawnow (por ejemplo, esperando a que el robot llegue), así que el robot
% nunca espera a ThingSpeak. Si falla la red, avisa y lo reintenta más tarde.
%
% Campos del canal:
%   1 X, 2 Y, 3 Z (mm), 4 Roll, 5 Pitch, 6 Yaw (°), 7 pieza (n.º de color), 8 etapa
%   status: texto libre (p. ej. "Rojo - agarre")
%
% Uso:
%   reg = RegistroThingSpeak(credencialesThingSpeak());
%   reg.encolar([x y z roll pitch yaw], idPieza, etapa, 'Rojo - agarre');
%   reg.vaciar(240);   % al final: espera hasta 240 s a que se envíe lo pendiente
%   delete(reg);

    properties
        IntervaloS   = 16     % s entre escrituras (15 del límite + 1 de margen)
        MaxIntentos  = 5      % reintentos por dato antes de descartarlo
        FuncionEnvio          % @(canal, writeKey, campos, status) -> id de entrada (> 0 = ok)
    end

    properties (SetAccess = private)
        Enviados = 0
        Cola                  % struct array: campos (1x8), status, intentos
    end

    properties (Access = private)
        Canal
        WriteKey
        Temporizador
        UltimoEnvio = []      % tic del último intento
    end

    methods
        function obj = RegistroThingSpeak(ts)
            obj.Canal = ts.canal;
            obj.WriteKey = ts.writeKey;
            obj.FuncionEnvio = @RegistroThingSpeak.enviarHttp;
            obj.Cola = struct('campos', {}, 'status', {}, 'intentos', {});
            obj.Temporizador = timer('ExecutionMode', 'fixedSpacing', 'Period', 1, ...
                'BusyMode', 'drop', 'Name', 'RegistroThingSpeak', ...
                'TimerFcn', @(~, ~) obj.procesar());
            start(obj.Temporizador);
        end

        function encolar(obj, pose, idPieza, etapa, status)
            % pose = [x y z roll pitch yaw]; idPieza y etapa numéricos; status texto
            if nargin < 5
                status = '';
            end
            obj.Cola(end+1) = struct('campos', [double(pose(:))', idPieza, etapa], ...
                'status', char(status), 'intentos', 0);
        end

        function n = pendientes(obj)
            n = numel(obj.Cola);
        end

        function vaciar(obj, maxS)
            % Espera (sin bloquear el timer) a que se envíe todo lo pendiente.
            t0 = tic;
            if obj.pendientes() > 0
                fprintf('ThingSpeak: enviando %d dato(s) pendiente(s) (~%.0f s)...\n', ...
                    obj.pendientes(), obj.pendientes() * obj.IntervaloS);
            end
            while obj.pendientes() > 0 && toc(t0) < maxS
                pause(0.5);
            end
            if obj.pendientes() > 0
                warning('ThingSpeak: quedaron %d dato(s) sin enviar.', obj.pendientes());
            end
        end

        function delete(obj)
            if ~isempty(obj.Temporizador) && isvalid(obj.Temporizador)
                stop(obj.Temporizador);
                delete(obj.Temporizador);
            end
        end
    end

    methods (Access = private)
        function procesar(obj)
            if isempty(obj.Cola) || (~isempty(obj.UltimoEnvio) && toc(obj.UltimoEnvio) < obj.IntervaloS)
                return;
            end
            dato = obj.Cola(1);
            obj.UltimoEnvio = tic;   % también tras un fallo: no saturar la API
            try
                id = obj.FuncionEnvio(obj.Canal, obj.WriteKey, dato.campos, dato.status);
                ok = isnumeric(id) && ~isempty(id) && id > 0;
                motivo = 'ThingSpeak respondió 0 (¿límite de 15 s o llave incorrecta?)';
            catch ME
                ok = false;
                motivo = ME.message;
            end
            if ok
                obj.Cola(1) = [];
                obj.Enviados = obj.Enviados + 1;
            else
                obj.Cola(1).intentos = dato.intentos + 1;
                if obj.Cola(1).intentos >= obj.MaxIntentos
                    warning('ThingSpeak: se descarta "%s" tras %d intentos: %s', ...
                        dato.status, obj.MaxIntentos, motivo);
                    obj.Cola(1) = [];
                else
                    warning('ThingSpeak: no se pudo enviar "%s" (intento %d): %s', ...
                        dato.status, obj.Cola(1).intentos, motivo);
                end
            end
        end
    end

    methods (Static)
        function id = enviarHttp(~, writeKey, campos, status)
            % POST a la API REST de ThingSpeak; devuelve el número de entrada (0 = rechazada)
            args = {'api_key', writeKey};
            for k = 1:numel(campos)
                args = [args, {sprintf('field%d', k), campos(k)}]; %#ok<AGROW>
            end
            if ~isempty(status)
                args = [args, {'status', status}];
            end
            opciones = weboptions('Timeout', 10);
            id = webwrite('https://api.thingspeak.com/update', args{:}, opciones);
            if ischar(id) || isstring(id)
                id = str2double(id);
            end
        end
    end
end
