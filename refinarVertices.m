function V = refinarVertices(borde, V0)
% Afina los vértices de un polígono convexo con los puntos del contorno:
% ajusta una recta a cada arista (solo con su parte central, lejos de las esquinas
% redondeadas) y toma como vértice la intersección de aristas consecutivas.
%   borde : m x 2 puntos del contorno (píxeles, centros de pixel)
%   V0    : n x 2 vértices aproximados, en orden
% Si una arista no tiene puntos suficientes o el resultado es raro, se conserva V0.
n = size(V0, 1);
V = V0;
centro = mean(V0, 1);
lineas = zeros(n, 3);    % [nx ny c]  con  nx*x + ny*y = c,  (nx, ny) unitario hacia afuera
perim = sum(vecnorm(circshift(V0, -1, 1) - V0, 2, 2));

for i = 1:n
    A = V0(i, :);
    B = V0(mod(i, n) + 1, :);
    L = norm(B - A);
    d = (B - A) / max(L, eps);
    nrm = [-d(2), d(1)];
    rel = borde - A;
    s = rel * d';
    dist = abs(rel * nrm');
    sel = s > 0.15 * L & s < 0.85 * L & dist < max(3, 0.06 * L);
    P = borde(sel, :);
    if size(P, 1) < 5
        nn = nrm;  c0 = A;
    else
        for it = 1:3                         % recta robusta (descarta puntos lejanos)
            c0 = mean(P, 1);
            [~, ~, W] = svd(P - c0, 'econ');
            nn = W(:, 2)';
            r = abs((P - c0) * nn');
            quedan = r < max(1.5, 2.5 * median(r));
            if all(quedan) || nnz(quedan) < 5
                break;
            end
            P = P(quedan, :);
        end
    end
    if (c0 - centro) * nn' < 0               % normal hacia afuera del polígono
        nn = -nn;
    end
    % Los puntos del contorno son centros de pixel: el borde real está 0.5 px afuera
    lineas(i, :) = [nn, nn * c0' + 0.5];
end

for i = 1:n
    j = mod(i - 2, n) + 1;                   % arista anterior (llega al vértice i)
    M = [lineas(j, 1:2); lineas(i, 1:2)];
    if abs(det(M)) < 1e-3
        continue;
    end
    p = (M \ [lineas(j, 3); lineas(i, 3)])';
    if norm(p - V0(i, :)) < 0.1 * perim / n   % evita saltos raros
        V(i, :) = p;
    end
end
end
