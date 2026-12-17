# Este juego existe de verdad

Convierte un trozo del mapa real en un nivel de [Godot](https://godotengine.org) que puedes recorrer a pie o volando. Las calles, las casas, la foto aérea y el relieve salen de datos abiertos y gratis, y el código lo ha escrito Claude Code a base de peticiones normales (están en [PROMPTS.md](PROMPTS.md)).

Lo hice para un vídeo del canal CirujanoRetro.
<!-- enlace al vídeo cuando esté publicado -->

![Kioto, sin y con los edificios reales de Japón](imagenes/kioto-antes-y-despues.jpg)

| Gion (Kioto) | Shibuya (Tokio) |
|---|---|
| ![Gion](imagenes/gion.jpg) | ![Shibuya](imagenes/shibuya.jpg) |
| **Peñíscola** | **Alcalá del Júcar** |
| ![Peñíscola](imagenes/peniscola.jpg) | ![Alcalá del Júcar](imagenes/alcala.jpg) |

## Qué hace

- Baja de OpenStreetMap las calles y los edificios de la zona que le pidas, y la foto aérea y el relieve del servicio oficial de cada país.
- Con eso levanta el terreno en 3D, extruye las casas, pone la foto encima y te suelta a pie para que recojas 5 aros y llegues a la luz naranja.
- En **Japón** hay más datos: los edificios de [Project PLATEAU](https://www.mlit.go.jp/plateau/) vienen con su forma real (tejados incluidos) y una foto de las fachadas. Con la tecla `B` ves la diferencia entre las cajas de OpenStreetMap y los edificios de verdad.
- Con `M` abres un mapa grande, y con `G` se abre Google Street View en el mismo punto donde estás, para comparar con la realidad.

![El juego, con el minimapa](imagenes/jugando.jpg)

## Qué necesitas

- **Godot 4.7** (lo he probado con la 4.7.1).
- **Python 3**, solo con su biblioteca estándar.
- **curl**, y **ffmpeg** solo para Japón (pega las teselas de la foto aérea).

Solo lo he probado en un Mac mini M4, no en Windows ni en Linux. Lo único específico de macOS es que `G` abre una ventana limpia de Chrome si lo encuentra en su ruta de macOS; si no, abre tu navegador por defecto.

## Cómo probarlo

```bash
# 1. Baja y prepara los datos (la primera vez; después queda en .cache/)
python3 preparar.py alcala peniscola     # España: poco peso
python3 preparar.py kioto gion shibuya   # Japón: baja también PLATEAU, ocupa cientos de MB

# 2. Juega
godot --path . -- --pueblo=alcala
```

`godot` es el ejecutable de Godot (en macOS, `/Applications/Godot.app/Contents/MacOS/Godot`). Los servidores gratuitos a veces van saturados: si falla una descarga, espera un rato y repite; lo que ya está bajado no se vuelve a pedir.

Para comprobar que todo carga sin abrir ventana: `godot --headless --path . -- --pueblo=alcala --probar`.

## Controles

| Tecla | Qué hace |
|---|---|
| `W` `A` `S` `D` | moverte |
| ratón | mirar (haz clic para capturarlo, `Esc` para soltarlo) |
| `Shift` | correr |
| `Espacio` | saltar |
| `M` | mapa grande |
| `G` | abrir Google Street View en este punto |
| `V` | volar. Volando: `E` o `Espacio` suben, `Q` baja, `Shift` va más rápido |
| `B` | solo en Japón: quitar o poner los edificios reales |
| `1` … `5` | cambiar de sitio (Kioto, Gion, Shibuya, Peñíscola, Alcalá), si has preparado los cinco |
| `R` | volver a empezar |
| `K` y `C` | claqueta (destello y pitido) y marca; escriben en `grabacion/registro.txt` para sincronizar una grabación de vídeo |

## Pon tu pueblo

Cada sitio es una entrada de `PUEBLOS` en `preparar.py`: un recuadro (`bbox`, sur-oeste-norte-este), el punto de salida (`inicio`) y la meta. Para uno de España basta eso:

```python
"mipueblo": dict(nombre="Mi pueblo", bbox=(40.00, -3.00, 40.01, -2.99),
                 inicio=(40.003, -2.997), meta=(40.007, -2.993), plantas=(2, 3), pared="#E8DAC0"),
```

Después `python3 preparar.py mipueblo` y `godot --path . -- --pueblo=mipueblo`. Si no sabes las coordenadas, dile a tu IA que las busque: con este repositorio abierto, «añade mi pueblo, X, y pruébalo» funciona razonablemente bien (ver [PROMPTS.md](PROMPTS.md)).

## Lo que es real y lo que está inventado

Esto es importante, y fuera de Japón es poco:

- **Real:** la forma de cada edificio y de cada calle (OpenStreetMap), la foto aérea y el relieve del terreno.
- **Inventado en España:** la **altura de las casas**. OpenStreetMap casi nunca la trae: en Peñíscola solo 3 de 459 edificios dicen lo que miden, y en Alcalá del Júcar ninguno de 745. El resto de alturas se eligen dentro del rango de plantas de cada pueblo (`plantas`). La foto aérea ayuda a que el conjunto parezca real, pero a pie verás cajas.
- **Japón:** 995 de 1.242 edificios en Higashiyama, 2.173 de 2.292 en Gion y 658 de 658 en Shibuya traen forma real y fotos de fachada (LOD2). Los templos y santuarios solo traen su volumen (LOD1): en la zona de Kiyomizu-dera, 54 de 54 edificios.

Las cifras las medí el 16 de diciembre de 2026 con las zonas que vienen en `preparar.py`.

## De dónde salen los datos

Este repositorio **no incluye ningún dato**: `preparar.py` los baja de cada servicio, que tiene sus propias condiciones. Repásalas antes de reutilizar lo que generes, sobre todo si lo publicas.

| Qué | De dónde | Atribución |
|---|---|---|
| Calles y edificios | [OpenStreetMap](https://www.openstreetmap.org/copyright), API `/api/0.6/map` | © colaboradores de OpenStreetMap (ODbL) |
| Foto aérea y relieve de España | PNOA y modelo digital del terreno, servicios WMS y WCS del Instituto Geográfico Nacional | © Instituto Geográfico Nacional (CC BY 4.0) |
| Foto aérea y relieve de Japón | Teselas del Instituto de Información Geoespacial de Japón | GSI Japan |
| Edificios de Japón | [Project PLATEAU](https://www.mlit.go.jp/plateau/), del Ministerio de Territorio japonés (CityGML) | MLIT Project PLATEAU (licencia compatible con CC BY 4.0) |
| Street View | Solo se abre su dirección en el navegador. No se descarga ni se guarda nada de Google | — |

El propio juego pinta la atribución abajo a la derecha.

## Licencia

El código de este repositorio es [MIT](LICENSE). Los datos que descarga tienen las suyas, las de la tabla de arriba.
