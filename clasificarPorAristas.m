function c = clasificarPorAristas(V, tolArista, tolAngulo)
% Clasifica una figura SOLO por el tamaño de sus aristas y la separación entre
% vértices (no usa el color).
%   V          : n x 2 vértices en mm (n = 3 o 4), se ordenan en sentido antihorario
%   tolArista  : diferencia relativa máxima para considerar dos aristas iguales (0.12)
%   tolAngulo  : grados de tolerancia para un ángulo recto (12)
%
% Clases:
%   'triangulo' : 3 vértices. Los tamaños (grande/mediano/chico) se asignan después
%                 juntando los triángulos de medidas casi iguales (agruparTamanos.m).
%   'cuadrado'  : 4 aristas iguales y ángulos rectos.
%   'rombo'     : 4 aristas en dos pares iguales (opuestas), un par distinto del otro
%                 (el paralelogramo del tangram). También 4 iguales sin ángulos rectos.
%   'desconocido'
if nargin < 2, tolArista = 0.12; end
if nargin < 3, tolAngulo = 12;   end

V = ordenarAntihorario(V);
n = size(V, 1);
E = circshift(V, -1, 1) - V;                  % arista i: del vértice i al i+1
L = vecnorm(E, 2, 2)';
ang = zeros(1, n);                            % ángulo interior en cada vértice
for i = 1:n
    a = -E(mod(i - 2, n) + 1, :);
    b =  E(i, :);
    ang(i) = acosd(max(-1, min(1, dot(a, b) / (norm(a) * norm(b)))));
end

c.n         = n;
c.V         = V;
c.aristas   = L;
c.angulos   = ang;
c.area      = polyarea(V(:, 1), V(:, 2));
c.perimetro = sum(L);
c.clase     = 'desconocido';
c.detalle   = '';
c.medida    = sqrt(c.area);                   % medida de tamaño para agrupar

igual = @(a, b) abs(a - b) / mean([a, b]) < tolArista;

switch n
    case 3
        Ls = sort(L);
        c.clase = 'triangulo';
        c.medida = Ls(3);                     % hipotenusa (la arista más larga)
        isosceles = igual(Ls(1), Ls(2));
        recto = abs(max(ang) - 90) < tolAngulo;
        if ~(isosceles && recto)
            c.detalle = sprintf('no es rectángulo isósceles (aristas %s mm, ángulos %s°)', ...
                mat2str(round(Ls, 1)), mat2str(round(sort(ang), 0)));
        end
    case 4
        cuatroIguales = (max(L) - min(L)) / mean(L) < tolArista;
        dosPares = igual(L(1), L(3)) && igual(L(2), L(4));
        rectos = all(abs(ang - 90) < tolAngulo);
        if cuatroIguales && rectos
            c.clase = 'cuadrado';
            c.medida = mean(L);
        elseif dosPares
            c.clase = 'rombo';
            c.medida = min(mean(L([1 3])), mean(L([2 4])));   % lado corto
            if cuatroIguales
                c.detalle = '4 aristas iguales pero sin ángulos rectos';
            end
        else
            c.detalle = sprintf('aristas %s mm sin pares iguales', mat2str(round(L, 1)));
        end
end
end

function V = ordenarAntihorario(V)
x = V(:, 1);  y = V(:, 2);
A = sum(x .* circshift(y, -1) - circshift(x, -1) .* y) / 2;
if A < 0
    V = flipud(V);
end
end
