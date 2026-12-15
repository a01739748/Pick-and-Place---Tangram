function idx = reducirPoligono(P, n)
% Reduce un polígono convexo P (m x 2, en orden) a n vértices: devuelve los índices de
% los n vértices que encierran el MAYOR área posible.
%   1. Arranque goloso: quita uno a uno el vértice que menos área pierde.
%   2. Mejora local: cada vértice elegido se mueve a cualquier punto del casco entre
%      sus vecinos si así crece el área (repite hasta que no mejore). Sin este paso,
%      en triángulos con puntas redondeadas las esquinas quedaban mal escogidas.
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
        % candidatos: puntos del casco entre el vecino anterior y el siguiente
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
