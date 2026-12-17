"""La parte de preparar.py que solo vale para Japón.

  - foto aérea y relieve: teselas del Instituto de Información Geoespacial de Japón (GSI), atribución «GSI Japan»
  - edificios: Project PLATEAU, del Ministerio de Territorio japonés (MLIT), licencia compatible con CC BY 4.0.
    Son CityGML: en LOD2 traen la forma real (tejados incluidos) y una foto de fachadas y tejado por edificio.
"""
import json
import math
import struct
import subprocess
import sys
import xml.etree.ElementTree as ET

UA = "cliente-generico-mapas/1.0"


def _bajar(url, destino, obligatorio=True, minimo=200):
    if destino.exists() and destino.stat().st_size > minimo:
        return True
    r = subprocess.run(["curl", "-sSf", "-m", "300", "--retry", "3", "-A", UA, "-o", str(destino), url], capture_output=True, text=True)
    if r.returncode:
        destino.unlink(missing_ok=True)
        if obligatorio:
            sys.exit(f"No he podido bajar {url}\n{r.stderr}")
        return False
    return True


def _pixel(lat, lon, z):
    """Coordenadas de píxel de la malla de teselas web (Mercator, teselas de 256)."""
    n = 256 * 2 ** z
    return (lon + 180) / 360 * n, (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n


def foto(clave, c, cache, destino, ancho, fondo):
    s, w, n, e = c["bbox"]
    z = 18
    x0, y0 = _pixel(n, w, z)
    x1, y1 = _pixel(s, e, z)
    tx0, ty0, tx1, ty1 = int(x0 // 256), int(y0 // 256), int(x1 // 256), int(y1 // 256)
    carpeta = cache / f"{clave}-foto"
    carpeta.mkdir(exist_ok=True)
    k = 0
    for ty in range(ty0, ty1 + 1):
        for tx in range(tx0, tx1 + 1):
            _bajar(f"https://cyberjapandata.gsi.go.jp/xyz/seamlessphoto/{z}/{tx}/{ty}.jpg", carpeta / f"t_{k:03d}.jpg")
            k += 1
    lado = 2048
    px, py = (lado, round(lado * fondo / ancho)) if ancho >= fondo else (round(lado * ancho / fondo), lado)
    filtro = (f"tile={tx1 - tx0 + 1}x{ty1 - ty0 + 1},crop={round(x1 - x0)}:{round(y1 - y0)}:{round(x0 - tx0 * 256)}:{round(y0 - ty0 * 256)},"
              f"scale={px}:{py}:flags=lanczos")
    r = subprocess.run(["ffmpeg", "-v", "error", "-y", "-start_number", "0", "-i", str(carpeta / "t_%03d.jpg"), "-vf", filtro,
                        "-frames:v", "1", "-update", "1", "-q:v", "3", str(destino)], capture_output=True, text=True)
    if r.returncode:
        sys.exit("ffmpeg (foto): " + r.stderr[-600:])
    print(f"  foto aérea: {k} teselas → {px}×{py}")


def relieve(clave, c, cache, ancho, fondo):
    s, w, n, e = c["bbox"]
    teselas = {}

    def tesela(tx, ty):
        if (tx, ty) not in teselas:
            datos = None
            for capa in ("dem5a", "dem5b", "dem5c"):
                f = cache / f"{capa}-15-{tx}-{ty}.txt"
                if not _bajar(f"https://cyberjapandata.gsi.go.jp/xyz/{capa}/15/{tx}/{ty}.txt", f, obligatorio=False):
                    continue
                filas = [[None if v == "e" else float(v) for v in linea.split(",")] for linea in f.read_text().split()]
                if datos is None:
                    datos = filas
                else:  # la capa siguiente rellena los huecos de la anterior
                    datos = [[b if a is None else a for a, b in zip(fa, fb)] for fa, fb in zip(datos, filas)]
                if all(v is not None for fila in datos for v in fila):
                    break
            teselas[(tx, ty)] = datos
        return teselas[(tx, ty)]

    def valor(ix, iy):
        t = tesela(ix // 256, iy // 256)
        return None if t is None else t[iy % 256][ix % 256]

    nx, nz = round(ancho / 3) + 1, round(fondo / 3) + 1
    h = []
    for j in range(nz):
        lat = n - (n - s) * j / (nz - 1)
        for i in range(nx):
            lon = w + (e - w) * i / (nx - 1)
            px, py = _pixel(lat, lon, 15)
            px, py = px - 0.5, py - 0.5
            ix, iy = int(px), int(py)
            u, v = px - ix, py - iy
            suma = peso = 0.0
            for dx, dy, p in ((0, 0, (1 - u) * (1 - v)), (1, 0, u * (1 - v)), (0, 1, (1 - u) * v), (1, 1, u * v)):
                a = valor(ix + dx, iy + dy)
                if a is not None and p > 0:
                    suma += a * p
                    peso += p
            h.append(suma / peso if peso else None)
    validos = [x for x in h if x is not None]
    if not validos:
        sys.exit("El GSI no ha devuelto relieve para esta zona.")
    anterior = validos[0]
    for k, x in enumerate(h):
        if x is None:
            h[k] = anterior
        else:
            anterior = x
    base = min(h)
    print(f"  relieve: de {base:.0f} a {max(h):.0f} m ({max(h) - base:.0f} m de desnivel), rejilla {nx}×{nz}")
    return base, {"nx": nx, "nz": nz, "x0": -ancho / 2, "z0": -fondo / 2, "dx": ancho / (nx - 1), "dz": fondo / (nz - 1),
                  "h": [round(x - base, 1) for x in h]}


def _mallas(bbox):
    """Códigos de la malla estadística japonesa de 1 km que pisa el recuadro."""
    s, w, n, e = bbox
    out = set()
    pasos = 12
    for a in range(pasos + 1):
        lat = s + (n - s) * a / pasos
        for b in range(pasos + 1):
            lon = w + (e - w) * b / pasos
            p, rlat = divmod(lat * 1.5, 1)
            q, rlat = divmod(rlat * 8, 1)
            r = int(rlat * 10)
            u, rlon = divmod(lon - 100, 1)
            v, rlon = divmod(rlon * 8, 1)
            t = int(rlon * 10)
            out.add(f"{int(p)}{int(u)}{int(q)}{int(v)}{r}{t}")
    return sorted(out)


def _nombre(el):
    return el.tag.rsplit("}", 1)[-1]


def _id(el):
    for k, v in el.attrib.items():
        if k.rsplit("}", 1)[-1] == "id":
            return v
    return None


def _anillos(el):
    """(id del anillo, [lat, lon, h, ...]) del contorno exterior de cada polígono que hay dentro de `el`."""
    for pol in el.iter():
        if _nombre(pol) != "Polygon":
            continue
        for ext in pol:
            if _nombre(ext) != "exterior":
                continue
            for ring in ext:
                for pos in ring:
                    if _nombre(pos) == "posList" and pos.text:
                        yield _id(ring), [float(x) for x in pos.text.split()]


def edificios(clave, c, cache, datos, a_xz, base):
    s, w, n, e = c["bbox"]
    carpeta = datos / clave
    tex = carpeta / "tex"
    tex.mkdir(parents=True, exist_ok=True)

    grupos = {}        # (edificio, imagen o "") -> [ [(x, y, z), ...], [(u, v), ...] o None ]
    origen = {}        # nombre local de la imagen -> url
    vistos, lod2, lod1 = set(), 0, 0
    tejados_arriba = tejados_abajo = 0

    for malla in _mallas(c["bbox"]):
        ficha = cache / f"plateau-{malla}.json"
        _bajar(f"https://api.plateauview.mlit.go.jp/datacatalog/citygml/m:{malla}", ficha, minimo=2)
        opciones = [(ciudad, f) for ciudad in json.loads(ficha.read_text()).get("cities", [])
                    for f in ciudad["files"].get("bldg", []) if f["code"] == malla]
        if not opciones:
            print(f"  PLATEAU no tiene edificios en la malla {malla}")
            continue
        opciones.sort(key=lambda o: (o[0]["cityName"] == c.get("ciudad"), o[0]["year"], o[1]["maxLod"]), reverse=True)
        url = opciones[0][1]["url"]
        gml = cache / f"plateau-{malla}.gml"
        print(f"  edificios de la malla {malla} ({opciones[0][1]['fileSize'] / 1e6:.0f} MB)…", flush=True)
        _bajar(url, gml)

        superficies = []   # (edificio, id de anillo, coords, es_tejado)
        texturas = {}      # id de anillo -> (imagen, [u, v, ...])
        for _, el in ET.iterparse(gml):
            nom = _nombre(el)
            if nom == "ParameterizedTexture":
                uri = next((x.text for x in el.iter() if _nombre(x) == "imageURI"), None)
                for tc in el.iter():
                    if _nombre(tc) == "textureCoordinates" and uri:
                        texturas[tc.get("ring", "").lstrip("#")] = (uri, [float(x) for x in tc.text.split()])
                el.clear()
            elif nom == "Building":
                ident = _id(el)
                if ident in vistos:
                    el.clear()
                    continue
                suyas = []
                for parte in el.iter():
                    if _nombre(parte) != "boundedBy":
                        continue
                    for sup in parte:
                        tipo = _nombre(sup)
                        if tipo not in ("WallSurface", "RoofSurface", "OuterCeilingSurface", "OuterFloorSurface"):
                            continue
                        for hijo in sup:
                            if _nombre(hijo) == "lod2MultiSurface":
                                suyas += [(rid, xs, tipo == "RoofSurface") for rid, xs in _anillos(hijo)]
                es_lod2 = bool(suyas)
                if not es_lod2:
                    for hijo in el:
                        if _nombre(hijo) == "lod1Solid":
                            suyas += [(None, xs, False) for _, xs in _anillos(hijo)]
                if suyas:
                    lats = [x for _, xs, _t in suyas for x in xs[0::3]]
                    lons = [x for _, xs, _t in suyas for x in xs[1::3]]
                    la, lo = (min(lats) + max(lats)) / 2, (min(lons) + max(lons)) / 2
                    if s <= la <= n and w <= lo <= e:
                        vistos.add(ident)
                        lod2 += es_lod2
                        lod1 += not es_lod2
                        superficies += [(ident, rid, xs, techo) for rid, xs, techo in suyas]
                el.clear()

        base_url = url.rsplit("/", 1)[0]
        for ident, rid, xs, techo in superficies:
            pts = []
            for k in range(0, len(xs) - 2, 3):
                x, z = a_xz(xs[k], xs[k + 1])
                pts.append((x, xs[k + 2] - base, z))
            if len(pts) > 1 and pts[0] == pts[-1]:
                pts.pop()
            if len(pts) < 3:
                continue
            uv = None
            imagen = ""
            if rid in texturas:
                uri, crudo = texturas[rid]
                pares = list(zip(crudo[0::2], crudo[1::2]))[:len(pts)]
                if len(pares) == len(pts):
                    imagen = uri.rsplit("/", 1)[-1]
                    origen[imagen] = f"{base_url}/{uri}"
                    uv = pares
            if techo:  # para saber en qué sentido vienen los polígonos
                ny = sum((a[2] - b[2]) * (a[0] + b[0]) for a, b in zip(pts, pts[1:] + pts[:1]))
                tejados_arriba += ny > 0
                tejados_abajo += ny < 0
            grupos.setdefault((ident, imagen), []).append([pts, uv])

    faltan = [(u, tex / k) for k, u in origen.items() if not (tex / k).exists() or (tex / k).stat().st_size < 200]
    if faltan:
        print(f"  bajando {len(faltan)} fotos de fachadas…", flush=True)
        lista = cache / f"{clave}-fotos.curl"
        lista.write_text("".join(f'url = "{u}"\noutput = "{d}"\n' for u, d in faltan))
        subprocess.run(["curl", "-sS", "--fail", "--parallel", "--parallel-max", "8", "--retry", "3", "-m", "900", "-A", UA, "--config", str(lista)])
    sin_foto = {k for k in origen if not (tex / k).exists() or (tex / k).stat().st_size < 200}

    girar = tejados_abajo > tejados_arriba
    with open(carpeta / "edificios.bin", "wb") as out:
        out.write(b"PLT1" + struct.pack("<I", len(grupos)))
        for (_, imagen), poligonos in grupos.items():
            if imagen in sin_foto:
                imagen = ""
            nombre = imagen.encode()
            out.write(struct.pack("<H", len(nombre)) + nombre + struct.pack("<I", len(poligonos)))
            for pts, uv in poligonos:
                if girar:
                    pts = pts[::-1]
                    uv = uv[::-1] if uv else uv
                out.write(struct.pack("<H", len(pts)))
                out.write(struct.pack(f"<{3 * len(pts)}f", *[v for p in pts for v in p]))
                if imagen:
                    out.write(struct.pack(f"<{2 * len(pts)}f", *[v for p in uv for v in p]))
    print(f"  {lod2 + lod1} edificios de PLATEAU: {lod2} con forma real y foto, {lod1} como caja · {len(origen) - len(sin_foto)} fotos"
          + (f" ({len(sin_foto)} no se han podido bajar)" if sin_foto else ""))
    return f"{clave}/edificios.bin"
