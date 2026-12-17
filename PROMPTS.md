# Los prompts

No hay ningún prompt mágico. Esto es lo que le fui pidiendo a [Claude Code](https://claude.com/claude-code); está resumido, quitando lo que no tiene que ver con el juego. Todo el código lo escribió Claude.

Primero le pedí que hiciera un plan, y para empezar:

1. > Descarga Godot y revisa en OpenStreetMap uno de estos pueblos, incluso los dos si quieres: Alcalá del Júcar y Peñíscola.

   Y me hizo los dos. Baja los datos, levanta el pueblo y deja un nivel jugable.

2. > De Japón entiendo que habrá más datos para que la recreación se asemeje más, ¿verdad? Kioto o Tokio a ser posible.

   Yo solo lo sospechaba. Fue Claude quien encontró los edificios en 3D del gobierno japonés, con la foto de cada fachada.

3. > ¿Se podría poner un minimapa que diga dónde estás en la vida real?

   De ahí salen el minimapa, el mapa grande (`M`) y, por su cuenta, el botón para abrir Street View (`G`), que yo no había pedido.

4. > ¿Gion está?

   Una pregunta de dos palabras, y añadió el barrio de las geishas de Kioto.

## Para pedirle tú el tuyo

Con este repositorio abierto en Claude Code (o en la herramienta que uses), algo así debería bastar:

> Añade mi pueblo, Villanueva de X, en Burgos, a `preparar.py`. Busca tú el recuadro y un punto de salida y una meta que estén en calles de verdad. Luego prepáralo y comprueba con `--probar` que carga.

Y si te sale un edificio raro o una calle sin foto, cuéntaselo igual de normal: «aquí hay una casa flotando, mira a ver».
