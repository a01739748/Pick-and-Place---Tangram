%% Compila probarTangram con MATLAB Compiler (ejecutable independiente)
% El ejecutable sirve para la plataforma donde se compila: Windows (.exe), Linux x86-64
% o macOS. Para correrlo en otra computadora sin MATLAB hay que instalar el MATLAB
% Runtime de la MISMA versión (R2026b), gratis en mathworks.com/products/compiler/matlab-runtime.html
% OJO: MATLAB Runtime no existe para Raspberry Pi (ARM). Ver LEEME.md.
%
% Uso del ejecutable (en una terminal, en la carpeta donde quieras los resultados):
%   probarTangram                -> pruebas automáticas + foto de prueba incluida
%   probarTangram autoprueba     -> solo pruebas automáticas
%   probarTangram foto.jpg       -> esa foto
%   probarTangram raspberry      -> foto nueva de la Raspberry (red RED_Tangram)
% Si junto al ejecutable (carpeta de trabajo) pones un calibracion_tablero.mat nuevo,
% se usa ese en lugar del que va adentro.
carpeta = fileparts(mfilename('fullpath'));
if isempty(carpeta), carpeta = pwd; end
salida = fullfile(carpeta, '..', 'compilado', computer('arch'));
if ~exist(salida, 'dir'), mkdir(salida); end

incluidos = fullfile(carpeta, {'camaraPara2.mat', 'calibracion_tablero.mat', 'foto_prueba.jpeg'});
opciones = compiler.build.StandaloneApplicationOptions(fullfile(carpeta, 'probarTangram.m'), ...
    'ExecutableName', 'probarTangram', ...
    'OutputDir', salida, ...
    'AdditionalFiles', incluidos, ...
    'TreatInputsAsNumeric', 'off', ...
    'Verbose', 'off');
resultado = compiler.build.standaloneApplication(opciones);
fprintf('Ejecutable listo en: %s\n', salida);
disp(resultado.Files);
