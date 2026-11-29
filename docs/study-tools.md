# Herramientas para editar y estudiar en Nala

Abrí un apunte desde la biblioteca. Para editar, activá **Modo editor**. **Modo lectura** permite recorrer las hojas y escuchar audio vinculado. La barra de edición incluye **Formas** e **Insertar texto** y se desplaza cuando falta espacio. En **Más herramientas** están el **Tipo de hoja**, las imágenes, los favoritos, las plantillas, la búsqueda, el audio y ChatGPT.

En **Páginas**, mantené pulsada una miniatura en **Modo editor** para mover la hoja a otra posición o eliminarla. **Deshacer** revierte cualquiera de los dos cambios.

## 1. Formas

Tocá **Formas** en la barra de edición, elegí **Línea**, **Rectángulo** o **Elipse** y arrastrá sobre la hoja. Usan el color y grosor actuales.

Con **Trazo libre · mantener para formar**, dibujá una forma y mantené la punta quieta unos 0,65 segundos antes de levantarla. Si Nala reconoce una línea, rectángulo o elipse, muestra la forma corregida; los trazos que no reconoce conservan su forma libre.

## 2. Selección completa

Elegí **Selección** y arrastrá un rectángulo sobre tinta, texto o imágenes. Después, arrastrá desde dentro de la selección para moverla.

- Mantené la punta quieta sobre la hoja para abrir el menú. Con una selección aparecen **Copiar**, **Cortar**, **Duplicar** y **Eliminar**. Para pegar, deseleccioná y mantené la punta donde querés insertar el contenido. **Pegar** usa la imagen del portapapeles de Android o, si no hay una, la selección que copiaste en Nala.
- Arrastrá una esquina del marco para cambiar el tamaño en proporción. Arrastrá el control redondo para girar la selección. Cada arrastre se puede deshacer.
- Elegí un color de tinta para cambiar el color de los trazos y cuadros de texto seleccionados.

Con teclado: `Ctrl+C`, `Ctrl+X`, `Ctrl+V` y `Ctrl+D`; `Supr` elimina. **Deshacer** y **Rehacer** también están disponibles, con `Ctrl+Z` y `Ctrl+Mayús+Z`.

## 3. Texto e imágenes

En **Insertar texto**, escribí el contenido, elegí **Tamaño** y pulsá **Insertar**. Para corregirlo, seleccioná el cuadro, tocá **Editar texto** y guardá los cambios.

En **Más herramientas → Imagen** podés elegir un archivo PNG o JPEG de hasta 25 MB y aproximadamente 20 millones de píxeles. Las imágenes grandes se ajustan para trabajar en la hoja. El texto y las imágenes recién insertados quedan seleccionados para que puedas moverlos, cambiar su tamaño o girarlos.

## 4. Lápices favoritos

Elegí lápiz o resaltador, color y grosor. Abrí **Lápices favoritos → Guardar lápiz actual…**, escribí un nombre y pulsá **Guardar**. Elegir ese favorito recupera esos tres ajustes.

Se conservan en el dispositivo entre sesiones. Podés guardar hasta doce y eliminarlos con **Quitar favorito**.

## 5. Pestañas y vista dividida

Desde **Opciones del cuaderno → Abrir otro apunte**, abrí el segundo documento. Las pestañas aparecen sólo cuando hay varios apuntes; esa fila también ofrece **Abrir otro apunte**. Tocá su nombre para cambiar de documento; cada uno conserva su navegación y zoom.

**Opciones del cuaderno → Vista dividida** muestra dos apuntes: lado a lado en pantallas amplias y uno encima del otro en las más estrechas. Tocá el panel que querés usar para activarlo. **Una sola vista** vuelve al apunte activo.

La cruz de cada pestaña la cierra; **Cerrar espacio de trabajo** vuelve a la biblioteca. Nala intenta guardar antes de cerrar y mantiene abierta la pestaña si necesita resolver un error de guardado.

## 6. Plantillas y portadas

Abrí **Plantillas y portadas**. Hay hojas en blanco, rayadas, cuadriculadas, punteadas, **Cornell** y **Agenda semanal**.

**Importar PDF** e **Importar imagen** agregan plantillas propias para reutilizar en esta biblioteca del dispositivo. Admiten archivos de hasta 50 MB; las imágenes deben ser PNG/JPEG y los PDF deben abrirse sin contraseña. Cada página de un PDF multipágina queda disponible como plantilla.

Al elegir una plantilla, seleccioná **Aplicar a esta hoja**, que cambia el fondo y conserva su contenido, o **Agregar hoja con esta plantilla**, que crea una hoja con las dimensiones de la plantilla. Para las plantillas importadas también aparece **Usar como portada**; la portada identifica el apunte en la biblioteca.

## 7. Buscar y reconocer texto

En la biblioteca, **Buscar en todos los apuntes** busca en títulos, materias, comentarios, texto insertado, texto original de PDF y texto reconocido guardado. **Buscar en apunte** limita la búsqueda al documento abierto. Tocá una coincidencia para ir a su página. Los PDF escaneados necesitan reconocimiento; los protegidos deben desbloquearse en el editor para leer su texto original.

Dentro de la búsqueda, desplegá **Reconocer y corregir texto**, elegí **Apunte** y **Página**, y pulsá **Reconocer página**. Revisá el resultado, corregilo y elegí **Guardar texto**. También podés usar **Editar texto reconocido** para ingresarlo manualmente. Si modificás el contenido de la página, volvé a reconocerla o corregir su texto para mantener la búsqueda actualizada.

En Android, el reconocimiento de tinta manuscrita requiere **Descargar modelo español**: la descarga es explícita, necesita conexión y la interfaz indica unos 20 MB. Después procesa localmente la tinta escrita en Nala. **Eliminar modelo** libera ese recurso.

En Linux, el OCR local requiere Tesseract con el idioma español `spa`, instalado desde el sistema. Está orientado a texto impreso y escaneos; puede fallar con manuscritos. Si falta el motor o el idioma, Nala lo indica y permite editar el texto manualmente. El texto guardado forma parte del apunte: podés buscar en Linux el texto reconocido y guardado en Android, incluso si Linux no tiene un motor OCR disponible.

## 8. Audio de clase vinculado a la tinta

Abrí **Audio de clase** y pulsá **Grabar clase**. En Android, permití el micrófono cuando el sistema lo solicite. Los trazos nuevos quedan vinculados al momento en que empezaste a escribirlos. Pulsá **Detener y guardar** al terminar.

En **Modo lectura**, tocá un trazo vinculado para escuchar desde ese momento. En el panel, **Escuchar** reproduce una grabación guardada; también podés detenerla, renombrarla o eliminarla. Al eliminar el audio se conserva la tinta.

Cambiar de panel activo, cerrar el panel o salir intenta detener y guardar el audio. Si aparece **Grabación pendiente de guardar**, mantené la pestaña abierta y usá **Reintentar guardar**. **Descartar grabación pendiente** requiere confirmación y conserva la tinta sin sus vínculos a ese audio.

En Linux se necesitan herramientas de audio de PipeWire o ALSA: `pw-record`/`pw-play` o `arecord`/`aplay`, además de un micrófono disponible.

## Conectar ChatGPT

Para vincular una cuenta compatible, abrí **Ajustes → ChatGPT → Continuar con ChatGPT** y autorizá la conexión en el navegador. En Android, tocá **Volver a Nala** al terminar. [Uso del plan de ChatGPT en otras apps](https://help.openai.com/en/articles/20001542-using-your-chatgpt-plan-in-other-apps-and-sites)

Dentro de un apunte, abrí **Más herramientas → ChatGPT**. Podés hacer preguntas, iniciar un **Nuevo chat** y volver al **Historial de chats**. Nala selecciona todas las hojas por defecto. Usá **Cambiar páginas** para elegir cuáles enviar con tu pregunta. Tocá una referencia como **Hoja 7** para abrirla. Los chats se guardan por apunte en el dispositivo.

Si un apunte ya tiene una hoja Markdown, podés corregirla desde **Modo editor → Opciones del cuaderno → Editar Markdown**.

El símbolo Blossom pertenece a OpenAI. [Guía de marca](https://openai.com/brand/)

## Guardado y alcance

Las herramientas funcionan con guardado local. Para compartir la biblioteca entre dispositivos, consultá la [guía del servidor privado](server-setup.md).

**Opciones del cuaderno → Exportar PDF** conserva fondos, tinta, texto e imágenes. Las grabaciones se consultan dentro de Nala.

Nala 0.5 abre los cuadernos anteriores con sus datos existentes. Para usar objetos y audio de clase entre dispositivos, instalá 0.5 en ambos antes de editar esos apuntes: las versiones anteriores desconocen los campos nuevos y pueden omitirlos al guardar.
