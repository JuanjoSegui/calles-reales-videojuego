#!/usr/bin/env python3
"""Baja un pueblo y lo deja listo para el juego de Godot.

Uso:  python3 preparar.py alcala peniscola

Para sitios de España, tres fuentes, todas gratis (las de Japón están en japon.py):
  - edificios y calles: OpenStreetMap (ODbL), API /api/0.6/map
  - foto aérea: PNOA, WMS del Instituto Geográfico Nacional (CC BY 4.0)
  - relieve: modelo digital del terreno, WCS del IGN (CC BY 4.0)
Lo descargado se guarda en .cache/ y no se vuelve a pedir. Escribe datos/<pueblo>.json y datos/<pueblo>.jpg.
Para añadir otro pueblo de España basta una entrada en PUEBLOS.
"""
import json
import math
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
import zlib
from collections import deque
from pathlib import Path

import japon

AQUI = Path(__file__).resolve().parent
CACHE = AQUI / ".cache"
DATOS = AQUI / "datos"

# bbox = (sur, oeste, norte, este) · inicio y meta = (lat, lon) · plantas = rango para los edificios que no lo dicen
PUEBLOS = {
    "alcala": dict(nombre="Alcalá del Júcar", bbox=(39.1892, -1.4336, 39.1958, -1.4256),
                   inicio=(39.19093, -1.42822), meta=(39.19115, -1.43009), plantas=(2, 3), pared="#E8DAC0"),
    "peniscola": dict(nombre="Peñíscola", bbox=(40.3556, 0.4012, 40.3622, 0.4102),
                      inicio=(40.35815, 0.40565), meta=(40.35887, 0.40763), plantas=(3, 4), pared="#F3EEE4"),
    "kioto": dict(pais="jp", ciudad="京都市", nombre="Kioto", bbox=(34.9932, 135.7775, 34.9995, 135.7860),
                  inicio=(34.99640, 135.78080), meta=(34.99857, 135.77915), meta_nombre="la pagoda de Yasaka", plantas=(2, 2), pared="#DDD5C4"),
    "shibuya": dict(pais="jp", ciudad="渋谷区", nombre="Tokio, Shibuya", bbox=(35.6584, 139.6968, 35.6638, 139.7040),
                    inicio=(35.65930, 139.70055), meta=(35.65965, 139.69885), meta_nombre="el 109", plantas=(3, 9), pared="#D9D9D6"),
    "gion": dict(pais="jp", ciudad="京都市", nombre="Kioto, Gion", bbox=(35.0002, 135.7715, 35.0068, 135.7795),
                 inicio=(35.00175, 135.77467), meta=(35.00568, 135.77478), meta_nombre="el puente Tatsumi", plantas=(2, 3), pared="#DDD5C4"),
}

ANCHOS = {"primary": 8, "secondary": 7, "tertiary": 6.5, "unclassified": 5.5, "residential": 4.5, "living_street": 4,
          "pedestrian": 3.5, "service": 3.5, "track": 3, "footway": 2, "path": 1.8, "steps": 2, "cycleway": 2}


def bajar(url, destino):
    if destino.exists() and destino.stat().st_size > 1000:
        return
    print(f"  bajando {destino.name}…", flush=True)
    r = subprocess.run(["curl", "-sSf", "-m", "120", "--retry", "3", "-A", "cliente-generico-mapas/1.0", "-o", str(destino), url])
    if r.returncode:
        destino.unlink(missing_ok=True)
        sys.exit(f"No he podido bajar {destino.name}. Los servidores gratuitos a veces están saturados: espera un rato y repite.")


def leer_relieve(ruta):
    crudo = ruta.read_bytes().decode("latin-1")
    texto = crudo[crudo.index("ncols"):]
    cab, valores = {}, []
    for linea in texto.splitlines():
        t = linea.split()
        if not t:
            continue
        if t[0].startswith("--"):
            break
        if re.match(r"[A-Za-z]", t[0]):
            cab[t[0].lower()] = float(t[1])
        else:
            valores.extend(float(x) for x in t)
    nx, nz = int(cab["ncols"]), int(cab["nrows"])
    nulo = cab.get("nodata_value", -9999.0)
    valores = [0.0 if v == nulo or v < -100 else v for v in valores[:nx * nz]]
    dx = cab.get("cellsize", cab.get("dx"))
    dy = cab.get("cellsize", cab.get("dy"))
    return nx, nz, cab["xllcorner"], cab["yllcorner"], dx, dy, valores


def anillos(segmentos):
    """Une los tramos `outer` de una relación en anillos cerrados."""
    segs = [list(s) for s in segmentos if len(s) > 1]
    fuera = []
    while segs:
        cur = segs.pop(0)
        while cur[0] != cur[-1]:
            for i, s in enumerate(segs):
                if s[0] == cur[-1]:
                    cur += segs.pop(i)[1:]
                    break
                if s[-1] == cur[-1]:
                    cur += segs.pop(i)[::-1][1:]
                    break
            else:
                break
        if cur[0] == cur[-1] and len(cur) > 3:
            fuera.append(cur)
    return fuera


def area(p):
    return abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:] + p[:1]))) / 2


def preparar(clave):
    c = PUEBLOS[clave]
    s, w, n, e = c["bbox"]
    lat0, lon0 = (s + n) / 2, (w + e) / 2
    kx, kz = 111320 * math.cos(math.radians(lat0)), 110574
    a_xz = lambda lat, lon: [round((lon - lon0) * kx, 2), round(-(lat - lat0) * kz, 2)]
    ancho, fondo = (e - w) * kx, (n - s) * kz
    print(f"== {c['nombre']}  ({ancho:.0f} × {fondo:.0f} m)")

    CACHE.mkdir(exist_ok=True)
    DATOS.mkdir(exist_ok=True)
    (DATOS / ".gdignore").touch()
    osm = CACHE / f"{clave}.osm"
    foto = CACHE / f"{clave}.jpg"
    mdt = CACHE / f"{clave}.asc"
    bajar(f"https://api.openstreetmap.org/api/0.6/map?bbox={w},{s},{e},{n}", osm)
    if c.get("pais") == "jp":
        japon.foto(clave, c, CACHE, DATOS / f"{clave}.jpg", ancho, fondo)
        base, relieve = japon.relieve(clave, c, CACHE, ancho, fondo)
    else:
        base, relieve = relieve_y_foto_ign(clave, c, ancho, fondo, a_xz, kx, kz, foto, mdt)

    levantar(clave, c, osm, base, relieve, ancho, fondo, a_xz)


def relieve_y_foto_ign(clave, c, ancho, fondo, a_xz, kx, kz, foto, mdt):
    s, w, n, e = c["bbox"]
    px = 2048 if ancho >= fondo else round(2048 * ancho / fondo)
    py = round(2048 * fondo / ancho) if ancho >= fondo else 2048
    bajar("https://www.ign.es/wms-inspire/pnoa-ma?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetMap&LAYERS=OI.OrthoimageCoverage"
          f"&STYLES=&CRS=CRS:84&BBOX={w},{s},{e},{n}&WIDTH={px}&HEIGHT={py}&FORMAT=image/jpeg", foto)
    bajar("https://servicios.idee.es/wcs-inspire/mdt?service=WCS&version=2.0.1&request=GetCoverage&coverageId=Elevacion4258_5"
          f"&subset=Lat({s},{n})&subset=Long({w},{e})&format=application/asc", mdt)
    shutil.copyfile(foto, DATOS / f"{clave}.jpg")

    # relieve
    nx, nz, xll, yll, cx, cy, alt = leer_relieve(mdt)
    base = min(alt)
    x0, z0 = a_xz(yll + (nz - 0.5) * cy, xll + 0.5 * cx)
    relieve = {"nx": nx, "nz": nz, "x0": x0, "z0": z0, "dx": cx * kx, "dz": cy * kz,
               "h": [round(v - base, 1) for v in alt]}
    print(f"  relieve: de {base:.0f} a {max(alt):.0f} m ({max(alt) - base:.0f} m de desnivel), rejilla {nx}×{nz}")
    return base, relieve


def levantar(clave, c, osm, base, relieve, ancho, fondo, a_xz):
    raiz = ET.parse(osm).getroot()
    nodos = {x.get("id"): (float(x.get("lat")), float(x.get("lon"))) for x in raiz.findall("node")}
    vias = {}
    for x in raiz.findall("way"):
        vias[x.get("id")] = ({t.get("k"): t.get("v") for t in x.findall("tag")},
                             [r.get("ref") for r in x.findall("nd") if r.get("ref") in nodos])
    contornos = [(i, t, r) for i, (t, r) in vias.items() if t.get("building", "no") != "no" and len(r) > 3 and r[0] == r[-1]]
    aguas = [r for t, r in vias.values() if t.get("natural") == "water" and len(r) > 3 and r[0] == r[-1]]
    for x in raiz.findall("relation"):
        t = {g.get("k"): g.get("v") for g in x.findall("tag")}
        if t.get("type") != "multipolygon":
            continue
        partes = [vias[m.get("ref")][1] for m in x.findall("member")
                  if m.get("type") == "way" and m.get("role") != "inner" and m.get("ref") in vias]
        if t.get("building", "no") != "no":
            contornos += [(x.get("id"), t, r) for r in anillos(partes)]
        elif t.get("natural") == "water":
            aguas += anillos(partes)

    def poligono(refs):
        p = []
        for r in refs:
            q = a_xz(*nodos[r])
            if not p or abs(q[0] - p[-1][0]) + abs(q[1] - p[-1][1]) > 0.05:
                p.append(q)
        if len(p) > 1 and abs(p[0][0] - p[-1][0]) + abs(p[0][1] - p[-1][1]) <= 0.05:
            p.pop()
        return p

    dentro = lambda q, m=0: abs(q[0]) <= ancho / 2 - m and abs(q[1]) <= fondo / 2 - m
    edificios, con_altura = [], 0
    for ident, t, refs in contornos:
        p = poligono(refs)
        if len(p) < 3 or area(p) < 6:
            continue
        centro = [sum(q[0] for q in p) / len(p), sum(q[1] for q in p) / len(p)]
        if not dentro(centro):
            continue
        h, real = None, False
        try:
            if "height" in t:
                h, real = float(t["height"].split()[0].replace(",", ".")), True
            elif "building:levels" in t:
                h, real = float(t["building:levels"].replace(",", ".")) * 3 + 0.5, True
        except ValueError:
            h = None
        con_altura += real
        if h is None:
            nombre = t.get("name", "").lower()
            if t.get("historic") == "castle" or "castillo" in nombre or "castell" in nombre:
                h = 14
            elif t.get("building") in ("church", "chapel", "cathedral") or t.get("amenity") == "place_of_worship":
                h = 14
            else:
                lo, hi = c["plantas"]
                h = (lo + zlib.crc32(ident.encode()) % (hi - lo + 1)) * 3 + 0.5
        edificios.append({"p": p, "h": round(h, 1)})

    calles, grafo, muros = [], {}, []
    for t, refs in vias.values():
        if t.get("barrier") == "city_wall" and len(refs) > 1:
            muros.append([a_xz(*nodos[r]) for r in refs])
        tipo = t.get("highway", "").replace("_link", "")
        if tipo not in ANCHOS or t.get("area") == "yes" or len(refs) < 2:
            continue
        pts = [a_xz(*nodos[r]) for r in refs]
        if not any(dentro(q) for q in pts):
            continue
        claves = ("name:ja-Latn", "name:ja_rm", "name:en", "name") if c.get("pais") == "jp" else ("name:es", "name")
        nombre = next((t[k] for k in claves if t.get(k)), "")
        bajo_tierra = t.get("tunnel", "no") != "no" or t.get("indoor", "no") != "no" or t.get("layer", "0").startswith("-")
        if bajo_tierra or re.fullmatch(r"B?\d+F", nombre):
            nombre = ""
        calles.append({"p": pts, "w": ANCHOS[tipo], "puente": t.get("bridge", "no") != "no", "n": nombre})
        for a, b in zip(refs, refs[1:]):
            grafo.setdefault(a, set()).add(b)
            grafo.setdefault(b, set()).add(a)

    # salida, meta y cinco objetos a por los que ir: todos sobre calles conectadas entre sí
    pos = {r: a_xz(*nodos[r]) for r in grafo}
    d2 = lambda a, b: (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2
    visto, componentes = set(), []
    for r in grafo:
        if r in visto:
            continue
        comp, cola = [], deque([r])
        visto.add(r)
        while cola:
            u = cola.popleft()
            comp.append(u)
            for v in grafo[u] - visto:
                visto.add(v)
                cola.append(v)
        componentes.append(comp)
    red = [r for r in max(componentes, key=len) if dentro(pos[r], 25)]
    ini_xz, meta_xz = a_xz(*c["inicio"]), a_xz(*c["meta"])
    inicio = pos[min(red, key=lambda r: d2(pos[r], ini_xz))]
    meta = pos[min(red, key=lambda r: d2(pos[r], meta_xz))]
    cerca = [pos[r] for r in red if d2(pos[r], meta) < 330 ** 2]
    elegidos = [inicio, meta]
    for _ in range(5):
        elegidos.append(max(cerca, key=lambda q: min(d2(q, x) for x in elegidos)))

    poligonos_agua = [p for p in (poligono(r) for r in aguas) if len(p) >= 3 and any(dentro(q) for q in p)]
    out = {"nombre": c["nombre"], "pared": c["pared"], "bbox": list(c["bbox"]), "ancho": round(ancho, 1), "fondo": round(fondo, 1),
           "cota_minima": round(base, 1), "relieve": relieve, "edificios": edificios, "calles": calles,
           "agua": poligonos_agua, "murallas": muros, "inicio": inicio, "meta": meta, "objetos": elegidos[2:]}
    if c.get("pais") == "jp":
        out["reales"] = japon.edificios(clave, c, CACHE, DATOS, a_xz, base)
        out["meta_nombre"] = c["meta_nombre"]
        out["credito"] = "© colaboradores de OpenStreetMap  ·  Edificios: MLIT Project PLATEAU  ·  Foto y relieve: GSI Japan"
    (DATOS / f"{clave}.json").write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"  OpenStreetMap: {len(edificios)} edificios ({con_altura} con altura o plantas en el mapa), {len(calles)} calles, "
          f"{len(muros)} tramos de muralla, {len(poligonos_agua)} láminas de agua")


if __name__ == "__main__":
    claves = sys.argv[1:] or list(PUEBLOS)
    for k in claves:
        if k not in PUEBLOS:
            sys.exit(f"No conozco «{k}». Disponibles: {', '.join(PUEBLOS)}")
        preparar(k)
