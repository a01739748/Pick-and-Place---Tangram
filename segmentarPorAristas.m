function seg = segmentarPorAristas(img, opc)
% Segmenta SOLO en escala de grises, por aristas (bordes), sin usar color.
if nargin < 2, opc = struct(); end
p = valores(opc);

if size(img, 3) == 3
    g = im2double(rgb2gray(img));
else
    g = im2double(img);
end
[filas, cols] = size(g);
roi = p.ROI;
if isempty(roi) || ~isequal(size(roi), [filas, cols])
    roi = true(filas, cols);
end

% --- Bordes (Canny + línea central del contorno negro para cerrar esquinas agudas sin fusionar piezas) ---
bordeOscuro = g < (imgaussfilt(g, 15) - 0.07);
bordeOscuro = bwmorph(bordeOscuro, 'thin', inf);
E = edge(g, 'canny', p.CANNY_UMBRALES, p.CANNY_SIGMA) | bordeOscuro;
E = bwareaopen(E, p.BORDE_MIN_PX);
Ed = imdilate(E, strel('disk', p.DILATAR_BORDES));
Ed = Ed | ~roi;

% --- Regiones cerradas ---
libres = imclearborder(~Ed, 4);
libres = imopen(libres, strel('disk', 1));
Ec = imclose(Ed, strel('disk', p.CERRAR_CONTORNO_PX));
llenos = imfill(Ec & roi, 'holes') & roi;
llenos = imopen(llenos, strel('disk', p.SEPARAR_PX));
llenos = imclearborder(llenos);
llenos = imfill(llenos | libres, 'holes');

ccR = bwconncomp(libres, 4);
stR = regionprops(ccR, 'Area', 'Centroid', 'BoundingBox', 'Image', 'PixelIdxList');
stR = stR([stR.Area] >= p.AREA_MINIMA_PX);

ccL = bwconncomp(llenos, 8);
etiquetaLleno = labelmatrix(ccL);
areaLleno = cellfun(@numel, ccL.PixelIdxList);

% --- Tablero ---
nDentro = zeros(1, ccL.NumObjects);
idObj = zeros(1, numel(stR));
for k = 1:numel(stR)
    c = round(stR(k).Centroid);
    lab = etiquetaLleno(min(max(c(2), 1), filas), min(max(c(1), 1), cols));
    if lab == 0
        lab = mode(double(etiquetaLleno(stR(k).PixelIdxList)));
    end
    idObj(k) = lab;
    if lab > 0
        nDentro(lab) = nDentro(lab) + 1;
    end
end
seg.mascaraTablero = false(filas, cols);
seg.esquinasTablero = [];
cand = find(nDentro >= 3);
if ~isempty(cand)
    [~, j] = max(areaLleno(cand));
    idTab = cand(j);
    seg.mascaraTablero(ccL.PixelIdxList{idTab}) = true;
    seg.mascaraTablero = imfill(seg.mascaraTablero, 'holes');
    seg.esquinasTablero = esquinasDeMascara(seg.mascaraTablero);
    if isequal(size(p.ESQUINAS_TABLERO_REF), [4, 2]) && ...
            mean(vecnorm(seg.esquinasTablero - p.ESQUINAS_TABLERO_REF, 2, 2)) > 6
        seg.esquinasTablero = p.ESQUINAS_TABLERO_REF;
    end
elseif isequal(size(p.ESQUINAS_TABLERO_REF), [4, 2])
    Eref = p.ESQUINAS_TABLERO_REF;
    seg.esquinasTablero = Eref;
    seg.mascaraTablero = poly2mask(Eref(:, 1), Eref(:, 2), filas, cols);
    idTab = -2;
    for k = 1:numel(stR)
        c = round(stR(k).Centroid);
        if seg.mascaraTablero(min(max(c(2), 1), filas), min(max(c(1), 1), cols))
            idObj(k) = idTab;
        end
    end
else
    idTab = -1;
end

% --- Regiones de salida ---
seg.regiones = struct('imagen', {}, 'origen', {}, 'centroide', {}, 'area', {}, ...
    'tipo', {}, 'mascaraCompleta', {});
for k = 1:numel(stR)
    if idObj(k) ~= idTab
        continue;
    end
    m = false(filas, cols);
    m(stR(k).PixelIdxList) = true;
    m = imfill(m, 'holes');
    seg.regiones = agregar(seg.regiones, m, 'casilla');
end

objetos = setdiff(find(areaLleno >= p.AREA_MINIMA_PX), idTab);
compacto = false(size(objetos));
grosores = [];
for n = 1:numel(objetos)
    j = objetos(n);
    m = false(filas, cols);
    m(ccL.PixelIdxList{j}) = true;
    m = imerode(m, strel('disk', p.DILATAR_BORDES));
    if nnz(m(:) & seg.mascaraTablero(:)) > 0.25 * nnz(m(:))
        continue;
    end
    st = regionprops(m, 'Solidity', 'Area');
    compacto(n) = ~isempty(st) && max([st.Solidity]) >= p.SOLIDEZ_MIN;
    if compacto(n)
        seg.regiones = agregar(seg.regiones, m, 'pieza');
        cascos = interioresAgrupados(libres, g, m, p);
        if ~isempty(cascos)
            [~, mx] = max(cellfun(@nnz, cascos));
            in = cascos{mx};
            if nnz(in) > 0.3 * nnz(m)
                per = regionprops(in, 'Perimeter');
                grosores(end + 1) = (nnz(m) - nnz(in)) / per(1).Perimeter; %#ok<AGROW>
            end
        end
    end
end
grosorBorde = p.GROSOR_BORDE_PIEZA_PX;
if ~isempty(grosores)
    grosorBorde = median(grosores);
end
seg.grosorBordePiezaPx = grosorBorde;

for n = find(~compacto)
    j = objetos(n);
    m = false(filas, cols);
    m(ccL.PixelIdxList{j}) = true;
    m = imerode(m, strel('disk', p.DILATAR_BORDES));
    if nnz(m(:) & seg.mascaraTablero(:)) > 0.25 * nnz(m(:))
        continue;
    end
    usado = false;
    for in = interioresAgrupados(libres, g, m, p)
        q = imdilate(in{1}, strel('disk', max(3, round(grosorBorde + 2)))) & m;
        seg.regiones = agregar(seg.regiones, bwconvhull(q), 'pieza');
        usado = true;
    end
    if ~usado
        for parte = partesCompactas(m, p)
            seg.regiones = agregar(seg.regiones, parte{1}, 'pieza');
        end
    end
end

if ~isempty(seg.regiones)
    esP = find(strcmp({seg.regiones.tipo}, 'pieza'));
    quitar = false(1, numel(seg.regiones));
    for a = 1:numel(esP)
        for b = a + 1:numel(esP)
            ia = esP(a); ib = esP(b);
            if quitar(ia) || quitar(ib), continue; end
            inter = nnz(seg.regiones(ia).mascaraCompleta & seg.regiones(ib).mascaraCompleta);
            if inter > 0.5 * min(seg.regiones(ia).area, seg.regiones(ib).area)
                if seg.regiones(ia).area >= seg.regiones(ib).area
                    quitar(ib) = true;
                else
                    quitar(ia) = true;
                end
            end
        end
    end
    seg.regiones(quitar) = [];
end

seg.expansionCasillaPx = p.EXPANSION_CASILLA_PX;
if ~isempty(seg.regiones) && any(seg.mascaraTablero(:))
    esC = strcmp({seg.regiones.tipo}, 'casilla');
    if nnz(esC) >= 5
        Ai = sum([seg.regiones(esC).area]);
        Pi = sum(arrayfun(@(r) sum(regionprops(r.imagen, 'Perimeter').Perimeter), seg.regiones(esC)));
        d = (nnz(seg.mascaraTablero) - Ai) / Pi;
        if isfinite(d) && d > 0 && d < 8
            seg.expansionCasillaPx = d;
        end
    end
end

seg.bordes = E;
seg.gris = g;
seg.mascaraGrandesGris = false(filas, cols);
end

function cascos = interioresAgrupados(libres, g, m, p)
frag = bwareaopen((libres | (g > 0.72)) & m, 10);
grupos = imclose(frag, strel('disk', 4)) & m;
cc = bwconncomp(grupos);
cascos = {};
for k = 1:cc.NumObjects
    if numel(cc.PixelIdxList{k}) < p.AREA_MIN_INTERIOR_PX
        continue;
    end
    q = false(size(m));
    q(cc.PixelIdxList{k}) = true;
    cascos{end + 1} = bwconvhull(q); %#ok<AGROW>
end
end

function partes = partesCompactas(m, p)
partes = {};
st = regionprops(m, 'Solidity', 'Area');
if isempty(st)
    return;
end
if max([st.Solidity]) >= p.SOLIDEZ_MIN
    partes = {m};
    return;
end
for r = p.RADIOS_SEPARAR
    a = imopen(m, strel('disk', r));
    cc = bwconncomp(a);
    stA = regionprops(cc, 'Solidity', 'Area');
    ok = find([stA.Solidity] >= p.SOLIDEZ_MIN & [stA.Area] >= p.AREA_MINIMA_PX);
    if ~isempty(ok)
        for k = ok
            q = false(size(m));
            q(cc.PixelIdxList{k}) = true;
            partes{end + 1} = q; %#ok<AGROW>
        end
        return;
    end
end
end

function regiones = agregar(regiones, m, tipo)
st = regionprops(m, 'Area', 'Centroid', 'BoundingBox', 'Image');
if isempty(st)
    return;
end
[~, i] = max([st.Area]);
st = st(i);
regiones(end + 1) = struct('imagen', st.Image, 'origen', st.BoundingBox(1:2) - 0.5, ...
    'centroide', st.Centroid, 'area', st.Area, 'tipo', tipo, 'mascaraCompleta', m);
end

function p = valores(opc)
p.CANNY_UMBRALES = [0.07, 0.18];
p.CANNY_SIGMA = 1.2;
p.BORDE_MIN_PX = 15;
p.DILATAR_BORDES = 1;
p.AREA_MIN_INTERIOR_PX = 60;
p.GROSOR_BORDE_PIEZA_PX = 4;
p.SOLIDEZ_MIN = 0.86;
p.RADIOS_SEPARAR = [4, 6, 8, 10];
p.SEPARAR_PX = 2;
p.CERRAR_CONTORNO_PX = 1;
p.AREA_MINIMA_PX = 220;
p.EXPANSION_CASILLA_PX = 2;
p.ROI = [];
p.ESQUINAS_TABLERO_REF = [];
f = fieldnames(opc);
for k = 1:numel(f)
    p.(f{k}) = opc.(f{k});
end
end

function E = esquinasDeMascara(mascara)
B = bwboundaries(mascara, 'noholes');
[~, i] = max(cellfun(@(b) size(b, 1), B));
borde = B{i}(:, [2 1]);
h = convhull(borde(:, 1), borde(:, 2));
casco = borde(h(1:end - 1), :);
V = refinarVertices(borde, casco(reducirPoligono(casco, 4), :));
s = V(:, 1) + V(:, 2); d = V(:, 1) - V(:, 2);
[~, i1] = min(s); [~, i3] = max(s); [~, i2] = max(d); [~, i4] = min(d);
E = V([i1, i2, i3, i4], :);
end