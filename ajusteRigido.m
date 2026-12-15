function aj = ajusteRigido(P, Q)
% Calcula dónde y con qué giro poner la pieza P en la casilla Q, VÉRTICE POR VÉRTICE:
%   1. Correspondencia de vértices por las ARISTAS: se prueban todas las formas de
%      recorrer la casilla (sin espejo) y se escoge la que iguala mejor la longitud de
%      cada arista de la pieza con la de la casilla (la hipotenusa con la hipotenusa,
%      el lado corto del rombo con el lado corto, etc.).
%   2. Con esos vértices emparejados, giro + traslación (sin escala) por mínimos
%      cuadrados: así cada vértice de la pieza cae sobre su vértice de la casilla.
%   3. Si varias correspondencias empatan (cuadrado: 4, rombo: 2, por simetría), se
%      escoge la de menor giro.
%   P, Q : n x 2 vértices en mm (se ordenan en sentido antihorario)
% aj: theta (° antihorario), R, t, rms (mm por vértice), errAristas (mm),
%     Pfit (pieza ya colocada), Q (casilla en el orden que corresponde a P), corresp
P = antihorario(P);
Q = antihorario(Q);
n = size(P, 1);
assert(size(Q, 1) == n, 'La pieza y la casilla tienen distinto número de vértices.');
LP = vecnorm(circshift(P, -1, 1) - P, 2, 2);

cand = struct('theta', {}, 'R', {}, 't', {}, 'rms', {}, 'errAristas', {}, 'Q', {}, 'corresp', {});
for k = 0:n - 1
    Qk = circshift(Q, -k, 1);
    LQ = vecnorm(circshift(Qk, -1, 1) - Qk, 2, 2);
    eA = sqrt(mean((LP - LQ).^2));            % arista i de la pieza vs arista i de la casilla
    cP = mean(P, 1);  cQ = mean(Qk, 1);
    H = (P - cP)' * (Qk - cQ);
    th = atan2(H(1, 2) - H(2, 1), H(1, 1) + H(2, 2));
    R = [cos(th), -sin(th); sin(th), cos(th)];
    t = cQ - (R * cP')';
    r = sqrt(mean(sum(((R * P')' + t - Qk).^2, 2)));
    cand(end + 1) = struct('theta', rad2deg(th), 'R', R, 't', t, 'rms', r, ... %#ok<AGROW>
        'errAristas', eA, 'Q', Qk, 'corresp', mod((0:n - 1) + k, n) + 1);
end

% 1) las que mejor igualan las aristas; 2) entre ellas, la de menor error de vértices;
% 3) empates por simetría -> menor giro
eMin = min([cand.errAristas]);
porAristas = find([cand.errAristas] <= eMin + max(2.0, 0.05 * mean(LP)));
rMin = min([cand(porAristas).rms]);
empatados = porAristas([cand(porAristas).rms] <= 1.5 * rMin + 1.0);
[~, j] = min(abs([cand(empatados).theta]));
aj = cand(empatados(j));
aj.Pfit = (aj.R * P')' + aj.t;
end

function V = antihorario(V)
x = V(:, 1);  y = V(:, 2);
if sum(x .* circshift(y, -1) - circshift(x, -1) .* y) < 0
    V = flipud(V);
end
end
