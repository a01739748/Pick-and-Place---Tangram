%% Lee las últimas entradas del canal PickAndPlace de ThingSpeak (para comprobar envíos)
clear; clc;
N = 20;   % número de entradas a leer

ts = credencialesThingSpeak();
url = sprintf('https://api.thingspeak.com/channels/%d/feeds.json', ts.canal);
r = webread(url, 'api_key', ts.readKey, 'results', N, 'status', 'true', ...
    weboptions('Timeout', 10));

if isempty(r.feeds)
    disp('El canal no tiene entradas.');
    return;
end

f = r.feeds;
if ~iscell(f)
    f = num2cell(f);
end
f = f(:);
nombres = {'X', 'Y', 'Z', 'Roll', 'Pitch', 'Yaw', 'Pieza', 'Etapa'};
T = table();
T.fecha = string(cellfun(@(e) e.created_at, f, 'UniformOutput', false));
for k = 1:8
    campo = sprintf('field%d', k);
    T.(nombres{k}) = cellfun(@(e) valor(e, campo), f);
end
T.status = string(cellfun(@(e) texto(e, 'status'), f, 'UniformOutput', false));
disp(T);

function v = valor(e, campo)
v = NaN;
if isfield(e, campo) && ~isempty(e.(campo))
    v = str2double(e.(campo));
end
end

function s = texto(e, campo)
s = '';
if isfield(e, campo) && ~isempty(e.(campo))
    s = e.(campo);
end
end
