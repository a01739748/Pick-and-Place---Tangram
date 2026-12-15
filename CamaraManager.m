classdef CamaraManager < handle
    properties
        Fuente = 'local'
        Url = 'http://192.168.50.1:8080'
        Formato = 'png'
        Timeout = 10
        CamLocal = []
    end

    methods
        function obj = CamaraManager(cfg)
            if nargin < 1, cfg = configTangram(); end
            if ischar(cfg) || isstring(cfg)
                obj.Fuente = 'http';
                obj.Url = char(cfg);
                return;
            end
            obj.Fuente = cfg.FUENTE_CAMARA;
            obj.Url = cfg.URL_CAMARA;
            if strcmp(obj.Fuente, 'local')
                obj.CamLocal = webcam(cfg.CAMARA_NOMBRE);
                obj.CamLocal.Resolution = cfg.CAMARA_RESOLUCION;
                obj.CamLocal.ExposureMode = 'manual';
                obj.CamLocal.WhiteBalanceMode = 'manual';
                obj.CamLocal.Exposure = cfg.CAMARA_EXPOSICION;
                obj.CamLocal.WhiteBalance = cfg.CAMARA_BALANCE_K;
            end
        end

        function img = snapshot(obj)
            if strcmp(obj.Fuente, 'local')
                img = snapshot(obj.CamLocal);
            elseif exist(obj.Url, 'file') == 2
                img = imread(obj.Url);
            else
                u = sprintf('%s/foto.%s?t=%d', obj.Url, obj.Formato, round(now * 1e8));
                img = webread(u, weboptions('Timeout', obj.Timeout, 'ContentType', 'image'));
            end
            if size(img, 3) == 1
                img = repmat(img, 1, 1, 3);
            end
        end

        function [img, archivo] = capturarYGuardar(obj, carpeta)
            if nargin < 2 || isempty(carpeta), carpeta = fullfile(pwd, 'fotos'); end
            if ~exist(carpeta, 'dir'), mkdir(carpeta); end
            img = obj.snapshot();
            archivo = fullfile(carpeta, sprintf('foto_%s.png', ...
                char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'))));
            imwrite(img, archivo);
        end

        function delete(obj)
            if ~isempty(obj.CamLocal)
                clear obj.CamLocal;
            end
        end
    end
end