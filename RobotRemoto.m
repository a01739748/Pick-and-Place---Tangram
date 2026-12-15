classdef RobotRemoto < handle
% Robot Lite 6 a través de la Raspberry. MATLAB hace la visión y manda los comandos;
% la Raspberry los ejecuta con el SDK de xArm (servidor_robot.py).
%
% Dos formas de mandar los comandos (cfg.CONEXION_ROBOT en configTangram.m):
%   'ssh'  -> ejecuta /opt/tangram/comando_robot.py en la Raspberry por SSH (con llave,
%             sin contraseña). Usa el ssh que ya trae Windows 10/11, macOS o Linux.
%   'http' -> directo al servidor del robot (puerto 8081) por la red.
%
%   robot = RobotRemoto(configTangram());
%   robot.estado()
%   robot.inicializar();
%   robot.mover([150 0 200], [180 0 0], 50);     % espera a que llegue
%   robot.pinza('abrir');
%   robot.pickAndPlace(plan, oA, oS, cfg);       % secuencia completa de una pieza
%   robot.stop();

    properties
        Conexion   = 'ssh'
        SshHost    = '192.168.50.1'
        SshUsuario = 'a01413199'
        SshLlave   = ''                          % por defecto ~/.ssh/tangram_pi
        Url        = 'http://192.168.50.1:8081'  % servidor (modo http) o --url remoto (ssh)
        Token      = 'tangram2026'
        Timeout    = 180                         % s: un pick & place puede tardar
    end

    methods
        function obj = RobotRemoto(varargin)
            % RobotRemoto(cfg)  o  RobotRemoto(url, token)  (modo http)
            if nargin >= 1 && isstruct(varargin{1})
                cfg = varargin{1};
                obj.Conexion = cfg.CONEXION_ROBOT;
                obj.SshHost = cfg.SSH_HOST;
                obj.SshUsuario = cfg.SSH_USUARIO;
                obj.SshLlave = cfg.SSH_LLAVE;
                obj.Url = cfg.URL_ROBOT;
                obj.Token = cfg.TOKEN_ROBOT;
            elseif nargin >= 1
                obj.Conexion = 'http';
                obj.Url = char(varargin{1});
                if nargin >= 2, obj.Token = char(varargin{2}); end
            end
            if isempty(obj.SshLlave)
                obj.SshLlave = fullfile(carpetaUsuario(), '.ssh', 'tangram_pi');
            end
        end

        function e = estado(obj)
            e = obj.pedir('GET', '/estado', []);
        end

        function inicializar(obj)
            obj.pedir('POST', '/inicializar', struct());
        end

        function p = mover(obj, xyz, rpy, vel, poseFija)
            % Mueve a [x y z] con [roll pitch yaw] y espera a que llegue.
            if nargin < 5, poseFija = false; end
            r = obj.pedir('POST', '/mover', struct('x', xyz(1), 'y', xyz(2), 'z', xyz(3), ...
                'roll', rpy(1), 'pitch', rpy(2), 'yaw', rpy(3), 'vel', double(vel), ...
                'esperar', true, 'pose_fija', logical(poseFija)));
            p = r.posicion;
        end

        function pinza(obj, accion, espera)
            if nargin < 3, espera = 1.0; end
            obj.pedir('POST', '/pinza', struct('accion', accion, 'espera_s', espera));
        end

        function r = pickAndPlace(obj, plan, oA, oS, cfg)
            % Manda la secuencia completa; la Raspberry la ejecuta sola (si la conexión
            % se cae a la mitad, el robot termina la pieza en vez de quedarse con ella).
            d = struct('agarre', plan.agarre, 'soltar', plan.soltar, ...
                'z_segura', cfg.Z_SEGURA, 'z_agarre', cfg.Z_AGARRE, 'z_soltar', cfg.Z_PLACE, ...
                'orient_agarre', oA, 'orient_soltar', oS, ...
                'vel_traslado', double(cfg.VEL_TRASLADO), 'vel_vertical', double(cfg.VEL_VERTICAL), ...
                'espera_pinza', cfg.ESPERA_PINZA);
            r = obj.pedir('POST', '/pick_place', d);
        end

        function stop(obj)
            obj.pedir('POST', '/stop', struct());
        end

        function desconectar(obj)
            obj.pedir('POST', '/desconectar', struct());
        end
    end

    methods (Access = private)
        function r = pedir(obj, metodo, ruta, datos)
            switch obj.Conexion
                case 'ssh',  r = obj.pedirSSH(metodo, ruta, datos);
                case 'http', r = obj.pedirHTTP(metodo, ruta, datos);
                otherwise,   error('Conexión desconocida: %s', obj.Conexion);
            end
            if isfield(r, 'ok') && ~r.ok
                error('RobotRemoto:falla', 'La Raspberry respondió con error en %s: %s', ruta, r.error);
            end
        end

        function r = pedirSSH(obj, metodo, ruta, datos)
            % ssh usuario@host comando_robot.py crudo MÉTODO RUTA  < datos.json
            if exist(obj.SshLlave, 'file') ~= 2
                error('RobotRemoto:llave', ['No existe la llave SSH %s.\nCórrela una vez: ' ...
                    'raspberry\\llave_windows.bat (Windows) o el ssh-keygen del LEEME.'], obj.SshLlave);
            end
            archivo = [tempname '.json'];
            limpiar = onCleanup(@() borrarSiExiste(archivo));
            fid = fopen(archivo, 'w');
            if isempty(datos), fprintf(fid, '{}'); else, fprintf(fid, '%s', jsonencode(datos)); end
            fclose(fid);
            remoto = sprintf('/opt/tangram/comando_robot.py --url %s crudo %s %s', ...
                urlRemota(obj.Url), metodo, ruta);
            cmd = sprintf(['ssh -i "%s" -o BatchMode=yes -o ConnectTimeout=8 ' ...
                '-o StrictHostKeyChecking=accept-new %s@%s "%s" < "%s"'], ...
                obj.SshLlave, obj.SshUsuario, obj.SshHost, remoto, archivo);
            [st, salida] = system(cmd);
            lineas = strtrim(splitlines(string(salida)));
            j = find(startsWith(lineas, "{"), 1, 'last');
            if isempty(j)
                error('RobotRemoto:ssh', ['No se pudo hablar con la Raspberry por SSH (código %d):\n%s\n' ...
                    '(¿computadora en RED_Tangram?, ¿host %s correcto?, ¿llave instalada?)'], ...
                    st, strtrim(salida), obj.SshHost);
            end
            r = jsondecode(char(lineas(j)));
        end

        function r = pedirHTTP(obj, metodo, ruta, datos)
            opciones = weboptions('MediaType', 'application/json', 'Timeout', obj.Timeout, ...
                'HeaderFields', {'X-Token', obj.Token}, 'ContentType', 'json');
            url = [obj.Url ruta];
            try
                if strcmp(metodo, 'GET')
                    r = webread(url, opciones);
                else
                    r = webwrite(url, datos, opciones);
                end
            catch ME
                error('RobotRemoto:http', ['La Raspberry no ejecutó %s: %s\n' ...
                    '(¿en RED_Tangram?, ¿servidor-robot-tangram activo?)'], ruta, ME.message);
            end
        end
    end
end

function c = carpetaUsuario()
c = getenv('USERPROFILE');          % Windows
if isempty(c), c = getenv('HOME'); end
end

function u = urlRemota(url)
% Dentro de la Raspberry el servidor se ve en 127.0.0.1 (mismo puerto que en la URL)
tok = regexp(url, ':(\d+)\s*/?$', 'tokens', 'once');
puerto = '8081';
if ~isempty(tok), puerto = tok{1}; end
u = ['http://127.0.0.1:' puerto];
end

function borrarSiExiste(f)
if exist(f, 'file') == 2, delete(f); end
end
