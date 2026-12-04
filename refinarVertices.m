function V = refinarVertices(borde, V0)
% Ajusta rectas a cada lado (lejos de las esquinas) para afinar los vertices
n = size(V0, 1);
V = V0;
centro = mean(V0, 1);
lineas = zeros(n, 3);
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
        for it = 1:3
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
    if (c0 - centro) * nn' < 0
        nn = -nn;
    end
    lineas(i, :) = [nn, nn * c0' + 0.5];
end

for i = 1:n
    j = mod(i - 2, n) + 1;
    M = [lineas(j, 1:2); lineas(i, 1:2)];
    if abs(det(M)) < 1e-3
        continue;
    end
    p = (M \ [lineas(j, 3); lineas(i, 3)])';
    if norm(p - V0(i, :)) < 0.1 * perim / n
        V(i, :) = p;
    end
end
end

function idx = reducirPoligono(P, n)
% Deja el contorno con n vertices tratando de conservar la mayor area
m = size(P, 1);
idx = (1:m)';
while numel(idx) > n
    k = numel(idx);
    areas = zeros(k, 1);
    for j = 1:k
        a = P(idx(mod(j - 2, k) + 1), :);
        b = P(idx(j), :);
        c = P(idx(mod(j, k) + 1), :);
        areas(j) = abs((b(1) - a(1)) * (c(2) - a(2)) - (b(2) - a(2)) * (c(1) - a(1))) / 2;
    end
    [~, jMin] = min(areas);
    idx(jMin) = [];
end
if numel(idx) < n
    return;
end

area = @(ii) polyarea(P(ii, 1), P(ii, 2));
mejor = area(idx);
for vuelta = 1:20
    mejoro = false;
    for j = 1:n
        ant = idx(mod(j - 2, n) + 1);
        sig = idx(mod(j, n) + 1);
        cand = mod((ant:ant + mod(sig - ant, m)) - 1, m) + 1;
        cand = cand(2:end - 1);
        for c = cand
            prueba = idx;
            prueba(j) = c;
            a = area(prueba);
            if a > mejor + 1e-9
                mejor = a;  idx = prueba;  mejoro = true;
            end
        end
    end
    if ~mejoro
        break;
    end
end
end
