# Pirecord

<img src="assets/brand/precord_orizzontale_chiaro.svg" alt="Pirecord" height="56">

**Descargar la última versión:**
[Android](https://github.com/pparce/pirecord-releases/releases/latest/download/pirecord.apk) ·
[macOS](https://github.com/pparce/pirecord-releases/releases/latest/download/pirecord-macos.dmg) ·
[Linux (x64, de prueba)](https://github.com/pparce/pirecord/releases/download/v1.0.0-b4101/pirecord-linux-x64.tar.gz)

Todas las versiones: [Android y macOS](https://github.com/pparce/pirecord-releases/releases) ·
[Linux](https://github.com/pparce/pirecord/releases)

Windows: todavía sin instalador publicado.

Android y macOS se compilan en un Mac (`tool/publicar.sh`); Linux y Windows, en su propio
equipo o con GitHub Actions (`.github/workflows/release.yml`, a mano). Los enlaces de
Android y macOS apuntan siempre a la última; el de Linux, a la 4101, hasta que se publique en
`pirecord-releases`.

- **Android**: firmado siempre con la misma clave (secretos `ANDROID_*` del repositorio), así
  que cada APK se instala encima del anterior. La clave vive en `android/app/release.jks` y
  `android/key.properties`, fuera de git: **guárdala aparte**; si se pierde, no se puede
  publicar una actualización que se instale encima.
- **macOS**: firma ad hoc (sin cuenta de Apple Developer). La primera vez: clic derecho › Abrir.
- **Windows**: instalador que actualiza encima, sin pedir administrador. Sin certificado de
  firma de código, SmartScreen avisa la primera vez («Más información › Ejecutar igualmente»).
- **Linux** (Omarchy / Arch): `tool/instalar-linux.sh` descarga la última versión
  (o usa el `.tar.gz` que se le pase), instala las dependencias con pacman, deja la app en
  `~/.local/share/pirecord` y la añade al lanzador. Las notas están en
  `~/.local/share/app.pnote.pnote` y no se tocan al actualizar. En otras distros: descomprimir y
  ejecutar `pirecord/pirecord`.

(Antes «pnote»: los identificadores internos, el paquete Dart, el formato `.pnote`
y el servidor de reenvío conservan ese nombre para no romper datos ni dispositivos ya enlazados. Las copias
de seguridad ya son `.pirecordbak`; las `.precordbak` y `.pnotebak` de antes se siguen abriendo.)

App de notas por voz, *local-first*, hecha con Flutter para **Android, iOS, macOS, Windows,
Linux y web**. Diseño: artefacto «App Note Vocale - Design» (Home «Oggi», Nota a bloques, Voce,
Widget). La interfaz está en italiano, como el diseño.

- Todo funciona en local, sin cuenta y sin red.
- Los dispositivos se sincronizan **directamente en la red local** y, **por internet**, a
  través de un pequeño **servidor de reenvío ciego** (`relay/`): solo ve bytes cifrados y guarda
  en un buzón lo que va para un dispositivo apagado.
- Todo lo que viaja va **cifrado de extremo a extremo**, y todo lo que se guarda va cifrado en reposo.
- El **móvil es el principal**. Un dispositivo nuevo solo entra si el móvil escanea su QR y
  alguien lo aprueba en el móvil con **huella, cara o PIN** (siempre).

## Arrancar

```bash
flutter pub get
flutter run                 # móvil (principal) o escritorio
flutter run -d macos        # escritorio
flutter test                # 24 pruebas
```

La versión web la sirve **el propio móvil** en la red local (no hay servidor aparte):

```bash
./tool/web_al_telefono.sh   # compila la web y la empaqueta en assets/web_bundle.bin (en git va vacío: no lo subas)
flutter run                 # en el móvil; luego, en el navegador: http://<ip-del-móvil>:47820
```

La dirección aparece en el móvil, en Impostazioni. Sin ese paso, el asset va vacío y el móvil
contesta con una página que lo explica.

## Por internet: el servidor de reenvío

Por internet no hay peer to peer puro sin ningún servidor: los dos dispositivos necesitan un
punto de encuentro, y detrás de muchas redes móviles (CGNAT) no cabe una conexión directa. Por
eso hay un servidor mínimo, **ciego**:

- **Une túneles**: cada dispositivo mantiene una conexión con él y se le encuentra por su
  *buzón* (SHA-256 de un token secreto que solo tiene ese dispositivo). La sesión cifrada de
  extremo a extremo va por dentro del túnel, igual que en la red local.
- **Guarda buzones**: si el otro está apagado, los cambios se le dejan en sobres sellados
  (XChaCha20-Poly1305 con la clave de `DH(estática, estática)` de los dos dispositivos
  enlazados) y los recoge al conectarse. El escritorio puede escribir con el móvil cerrado, y
  el móvil lo recibe al abrirse.
- **Sirve la app web** por https en el mismo dominio, así que en la web sí hay micrófono.
- Si alguien se hace con el servidor, solo ve tamaños, horas y qué buzones hablan entre sí.
  No puede leer ni modificar nada, ni colarse como dispositivo: sin el QR y la aprobación en
  el móvil no hay enlace.
- Límites: 30 días por mensaje, 64 MB por buzón y 2 GB en total.

Primero se prueba siempre la red local; el servidor solo se usa si no se llega directamente.

```bash
docker build -t note-relay .          # web + servidor en una imagen (FROM scratch)
docker run -p 8080:8080 -v note-data:/data note-relay
```

Detrás de un proxy con https (Traefik en Dokploy): la web queda en `https://dominio/` y el
reenvío en `wss://dominio/relay`. La web lo usa sola.

**Sin servidor por defecto.** La app funciona sola, sin ningún servidor. Para usar varios
dispositivos se conecta uno: en el móvil, *Collega un dispositivo* pide primero el QR de la
página `/connetti` del servidor (paso 1) y después el del dispositivo (paso 2); también desde
Impostazioni › Internet (QR o dirección a mano: vale `note.dominio.it` o `https://…`). Basta con
configurarlo en un lado: al enlazar, el otro adopta el del móvil; si el ordenador está en otra
red, en su pantalla del QR se le puede dar la dirección del servidor. Quien ya usaba uno lo
conserva (queda guardado). Se puede fijar uno al compilar con `--dart-define=RELAY_URL=…`.

### Tu propio servidor en Dokploy (plantilla) y conectar el móvil con un QR

La plantilla está en `dokploy/pirecord/` (`docker-compose.yml`, `template.toml`, `meta.json`,
formato de [Dokploy/templates](https://github.com/Dokploy/templates)). Usa la imagen
`ghcr.io/pparce/pirecord-server:latest` (amd64 y arm64), que publica
`.github/workflows/server-image.yml` en cada push a `main` que toque el servidor o la app web.
El paquete de GHCR tiene que ser **público** para que Dokploy lo descargue sin credenciales.

1. En Dokploy: proyecto › *Create Service* › *Compose* › *Advanced* › *Import*, pega lo que
   da `./dokploy/base64.sh` e *Import*. Genera un dominio y un `ADMIN_CODE` aleatorio (en
   *Environment*), con un volumen persistente para `/data`. *Deploy*.
2. Abre **`https://<dominio>/connetti`** en el ordenador y escribe el `ADMIN_CODE`. Sale un QR.
3. En el móvil: Impostazioni › **Collega un dispositivo** (o Internet › *Scansiona il QR del
   server*), huella o PIN, y listo: el móvil usa ese servidor y queda como su administrador.
   En la misma pantalla se sigue con el QR del ordenador. A los demás se les invita desde la app.

El QR lleva `NVS1:` + base64url de `{"r":"wss://<dominio>/relay","c":"<ADMIN_CODE>"}`; en un
servidor sin `ADMIN_CODE` la página lo enseña directamente, sin código. La dirección sale de
las cabeceras de Traefik (`X-Forwarded-Proto/Host`), o de `PUBLIC_URL` si se fija. Quien falla
el código muchas veces se queda bloqueado un rato (429).

**Solo con invitación.** Con la variable `ADMIN_CODE` (un secreto largo) el servidor deja de
ser abierto: quien no está autorizado se queda en espera y no puede mandar ni recibir nada.
En el móvil, Impostazioni › Internet › «Sono l'amministratore» con ese código: desde entonces
ese móvil administra el servidor, y autoriza solo a sus dispositivos enlazados (y a cada uno
nuevo al enlazarlo). A otras personas se las invita desde Impostazioni › Persone (invitación
de un solo uso, 14 días); en «Chi usa il server» se ve quién lo usa y se le quita el acceso
(a él y a los dispositivos que autorizó). Sin `ADMIN_CODE`, abierto como siempre.

**Notas compartidas.** Con las personas invitadas se comparten notas en vivo: «⋯» dentro de la
nota › Condividi con…, o pulsación larga en las tarjetas › Condividi (una nota o **varias
juntas**: a una persona que ya está, o a alguien nuevo con un QR o un enlace). La invitación
lleva las notas (`meta['inviteNotes']`, código → notas) y, al aceptarla, se le comparten solas.
Para recibir: «+» › **Condivisa** abre directamente la cámara para leer el QR de quien comparte
(o «Incolla l'invito»). La primera vez que se invita o se acepta, si el móvil sigue con el
nombre de fábrica, se pregunta el tuyo: es el que ven los demás (se cambia en Impostazioni ›
Condivisione). A cada persona se le puede poner un nombre propio, que solo ves tú (`alias` del
contacto) y no se pierde aunque ella vuelva a presentarse con el suyo. **Espacios compartidos**: en la lista de espacios, «⋯» › Condividi lo spazio (con quien ya
está o con un QR o enlace). Todas sus notas, también las que se añadan después, se comparten
solas con esas personas, y a ellas les aparece el mismo espacio. Lo que crea cualquiera de
ellas ahí le llega a quien lo compartió, que lo hace suyo y lo reparte a todos (`contribute`):
sirve como espacio familiar. Una nota que sale del espacio deja de compartirse. El espacio
principal no se comparte (tiene el mismo id en todos los móviles). Se guarda en
`meta['spaceShares']` (id → `with` / `from`). Van por el buzón del
servidor, en sobres sellados con las claves de los dos móviles. Solo viajan la nota y sus
bloques: el espacio, la categoría, el orden, si está fijada y si está borrada son de cada uno,
así que borrarla solo deja de compartirla. Quien comparte reenvía a los demás los cambios de
cada invitado.

Para desarrollar sin Docker: `cd relay && PORT=8080 DATA_DIR=/tmp/nv WEB_DIR=../build/web dart run bin/relay.dart`.

## Cómo se enlaza un dispositivo

1. **Escritorio**: la primera pantalla tiene **«Ho già pnote sul telefono»**, que va directo al QR
   (y a un código de 8 caracteres) sin pedir contraseña: la clave del almacén queda en el llavero
   del sistema (Llavero de macOS, el de credenciales de Windows, libsecret en Linux) y la app se
   abre sin más en adelante. Quien prefiera, puede crear en su lugar una contraseña, que se pedirá
   en cada arranque. **Web**: siempre contraseña (el navegador no tiene un llavero seguro); el QR
   está en Impostazioni › *Collega al telefono*.
2. **Móvil**: Impostazioni › *Collega un dispositivo*, se escanea el QR, se comprueba que el
   código coincide, *Approva* y luego huella, cara o PIN del sistema. Sin un bloqueo de pantalla
   configurado no se puede aprobar nada.
3. Se abre el canal cifrado y se mezclan los datos de los dos lados.

Si el móvil no llega al escritorio (por el cortafuegos, por ejemplo), en la pantalla del QR se
puede escribir la dirección del móvil y es el escritorio quien llama.

## IA local (prueba de concepto)

Si el dispositivo tiene el **modelo local**, es él quien interpreta cada frase dicha: un LLM
pequeño que corre con **llama.cpp** dentro de la app (paquete [`llamadart`](https://pub.dev/packages/llamadart)),
sin servidor ni cuenta. Las **reglas fijas** (`lib/voice/intent.dart`) dan una primera respuesta
al instante mientras piensa, y son lo único que hay sin modelo. Lo entendido se enseña en
«Azione capita» con la marca *IA locale · 1,2 s* y solo se aplica al confirmar.

- **Decide por intención** (`lib/ai/ai_prompt.dart`): lo que se acaba o hay que comprar → lista
  *spesa* («è finito il pane»); una cita → **evento** en el calendario, con hora solo si se dice;
  lo que hay que hacer → tarea; una pregunta sobre las notas → búsqueda; lo demás → nota.
- La salida va restringida a un esquema JSON (gramática de llama.cpp). El día, la urgencia y la
  hora se sacan de las palabras de la frase; el modelo solo decide mañana o tarde, porque un
  modelo tan pequeño se inventa horas y confunde días.
- **El modelo no va dentro de la app.** Al entrar por primera vez se pregunta si se quiere
  descargar; se baja una vez desde Hugging Face con comprobación SHA-256 y se guarda en la
  carpeta de datos de la app (no en la caché), así que sobrevive a las actualizaciones. Un
  aviso de sistema enseña el progreso de la descarga en Android.
- Impostazioni › *Intelligenza locale* › **Modello**: elegir entre Qwen3 1.7B (el más preciso,
  ≈4 s por frase en un móvil sin GPU), Qwen3 0.6B (≈2 s) y Gemma 3 1B. **Prova il modello**
  compara reglas y modelo con la misma frase y enseña lo que tarda. La elección es de cada
  dispositivo (no se sincroniza).
- Otro modelo: `--dart-define=AI_MODEL_URL=https://…/modelo.gguf` (y `AI_MODEL_SHA256=…`, o vacío).
- Requisitos: iOS 16.4+ y macOS 14+. En la web, los ficheros del motor están en
  `web/webgpu_bridge/` (`dart run llamadart:web_setup`; ≈45 MB). Va por WebGPU o, si no hay,
  por WebAssembly en un hilo.

```bash
cd tool/ai_eval && dart run bin/ai_eval.dart --cpu modelo1.gguf modelo2.gguf   # 27 frases: aciertos y tiempos
```

## Claude (MCP) y formato .pnote

**Formato .pnote** (`lib/data/exchange.dart`): un JSON legible con espacios, categorías y notas
con sus bloques (texto, checklist, tabla, imagen, widget) y los campos de tareas y eventos. Una
nota puede estar en varias categorías: `category` lleva la primera y `categories` la lista. No
lleva lo interno de la sincronización. Impostazioni › *Dati*: **Esporta tutto** e **Importa da
file**. Lo importado entra como copia (ids nuevos; espacios y categorías se reutilizan por
nombre), así que sirve para copias de seguridad, para llevar notas a otro sitio y para
transformarlas fuera y reimportarlas (con `replace`, desde el MCP, se sobrescriben las notas con
el mismo id).

**Servidor MCP** (`lib/mcp/`), solo en escritorio: Impostazioni › *Claude (MCP)* › **Collega
Claude**. Escucha en `http://127.0.0.1:47830/mcp` (Streamable HTTP, respuestas JSON), solo desde
este ordenador, con un token y rechazando peticiones desde páginas web. Corre mientras la app
está abierta y desbloqueada; lo que Claude cambia es un cambio normal y llega al móvil.

- Claude Code: el botón *Copia il comando* da
  `claude mcp add --transport http pnote http://127.0.0.1:47830/mcp --header "Authorization: Bearer …"`.
- Claude Desktop: *Copia la configurazione* da el bloque para `claude_desktop_config.json`, que pasa
  por `npx mcp-remote` (Claude Desktop solo habla stdio; hace falta Node.js).
- Herramientas: `pnote_overview`, `pnote_read`, `pnote_create_space`, `pnote_create` (muchas notas
  de una vez: la estructura inicial de un proyecto), `pnote_update`, `pnote_add_to_list`,
  `pnote_delete`, `pnote_duplicate` (notas o un espacio entero, como plantilla), `pnote_export` y
  `pnote_import`.

## Backup automático

En **Impostazioni › Backup** se activa con una **contraseña de backup**, distinta de
la de la app: en el móvil las notas se abren con una clave del llavero del
dispositivo que no sale de él, y la copia tiene que poder abrirse en otro.

- Cada día o cada semana (o nunca), mientras la app está abierta y desbloqueada,
  se guarda una copia cifrada (`.pirecordbak`: el `.pnote` entero con ChaCha20-Poly1305
  y una clave PBKDF2-SHA256 de la contraseña) en `<soporte de la app>/backups`. Se
  conservan las 10 últimas.
- **Android, fuera de la app**: esas copias diarias y una copia «viva», rehecha 10 s
  después de cada cambio, van también a `Documentos/Pirecord`, que **sobrevive a
  desinstalar la app**. Tras reinstalar: Impostazioni › Backup › Ripristina da un
  file, y la contraseña del backup (el backup queda activado con ella).
- **Android**: esa carpeta, y nada más (`res/xml/backup_rules.xml` y
  `data_extraction_rules.xml`), entra en la copia de seguridad del sistema en
  Google Drive. Android la sube cuando quiere (más o menos una vez al día, con wifi
  y cargando) y la devuelve al reinstalar o al pasar a un teléfono nuevo. Para
  forzarla al probar: `adb shell bmgr backupnow app.pnote.pnote`.
- **iOS**: la carpeta entra en el backup de iCloud.
- **A mano**: «Salva una copia in…» abre el selector del sistema (Google Drive,
  Archivos, un USB…).
- **Restaurar**: una copia del dispositivo, sin contraseña si se hizo aquí, o un
  fichero, con su contraseña. Las notas que existen vuelven a como estaban en la
  copia; las que faltan se añaden; no se borra nada.

### Copia en tu servidor

Impostazioni › Backup › «Attiva la copia sul server»: una sola copia cifrada en el servidor de
reenvío (`/backup/<id>`), que se sobrescribe tras los cambios (como mucho una vez por hora), así
que no crece. Se cifra en el teléfono con la contraseña del backup: el servidor solo guarda bytes.
El hueco (`id`) y la clave para escribirlo salen también de esa contraseña (PBKDF2), así que desde
un dispositivo en blanco basta con «Ripristina dal server» y la contraseña; al restaurar, ese
dispositivo sigue subiendo la copia. Nadie más puede pisarla (la primera escritura fija la clave),
y el servidor frena a quien pruebe muchos `id`. Se desactiva cuando quieras, dejando o borrando la
última copia. **El servidor necesita un volumen persistente en `/data`** (si no, la copia se pierde
en cada despliegue).

## Notificaciones

- **Notifica**, en el «+» y en el menú lateral: primero se elige cuándo y luego se
  escribe el texto. El título sale como notificación y el primer párrafo, como texto.
- **Cualquier nota** puede llevar una: «Altro › Notificami…» o la fila «Notifica» de sus
  propiedades. Se elige un temporizador (10 min, 30 min, 1 h, 3 h), «Stasera alle
  20:00», «Domani alle 09:00» o una fecha y hora. Las tarjetas muestran cuándo y cuánto falta.
- Se guarda en la nota (`remind`, hora local) y viaja con la sincronización: **cada
  dispositivo enlazado programa la suya**.
- **Android, iOS, macOS y Windows**: notificación del sistema programada; sale aunque la app
  esté cerrada, y al tocarla se abre la nota. En Android, a la hora exacta si se permite
  «Sveglie e promemoria»; si no, con algún minuto de margen. **Linux y web**: solo con la app
  abierta.
- Con la app abierta, además, sale una **alerta en el centro** con «Apri».
- **Recurrentes**: con un aviso puesto aparece la fila «Ripeti»: cada día, días
  laborables, cada semana, días elegidos (L M M G V S D), cada mes o cada año, a la hora del
  aviso (`remindRepeat`, y `remindDays` con días elegidos; `remind` es la primera vez). En
  Android, iOS y macOS se programa una notificación que el sistema repite sola (una por día
  de la semana si son varios), así que sigue saliendo aunque no se abra la app; en Windows,
  que no repite, se programan las 6 próximas y se rehacen al abrir la app.
- **Bandeja** (la campanita de arriba, junto a la lupa, con el número de las no leídas): los
  avisos que ya salieron en este dispositivo, por días. Al abrir la app se apuntan también los
  que salieron con ella cerrada. Tocar uno lo marca como leído y abre su nota; deslizarlo a
  la izquierda (o su menú) lo borra, con «Annulla»; arriba, «Segna tutte come lette»,
  «Elimina le lette» y «Elimina tutte». Abrir la nota desde la notificación o la alerta la da
  por leída. Se guarda cifrada en el almacén del dispositivo (`meta['inbox']`, sin
  sincronizar), los últimos 30 días y como mucho 200.

## Abitudini

En el «+» (y en el menú lateral), **Abitudine**: los días que toca (`days`, 1 = lunes) y los
días hechos (`log`). La tarjeta de Home enseña los últimos siete días (se tocan para
marcarlos) y la serie; dentro, la serie, el récord, el % de los últimos 30 días y las 16
últimas semanas, que también se tocan. Al ponerle una notificación se repite sola en los
días del hábito.

## Progetti

En el «+» (y en el menú lateral), **Progetto**: se le pone nombre y tipo (Casa, Lavoro,
Personale, Lungo termine, Studio, Salute, Viaggio u otro escrito a mano) y se abre.

- Propiedades: **tipo**, **estado** (Idea, In corso, In pausa, Completato), **fecha límite**
  (sale en el calendario mientras no esté completado) y **avance**.
- Los **pasos** son la checklist del proyecto; debajo, **Nel progetto**: tareas, notas y
  listas creadas dentro o vinculadas («Collega esistente»; cualquier nota tiene la fila
  «Progetto»). El avance cuenta pasos hechos y tareas hechas.
- En el registro: `kind: progetto`, `ptype`, `pstatus` (idea|attivo|pausa|fatto),
  `deadline`; lo vinculado lleva `project` con el id. Borrar el proyecto deja sus notas.
- Filtro «Progetti» en Home (visible por defecto).

## Obiettivi

Pestaña propia en la barra (Home · Calendario · **Obiettivi** · menú), en lugar del diario que
hubo hasta la 4103. Los objetivos no salen en Home (sí en la búsqueda y en el filtro «Obiettivi»
si se elige); las páginas del diario que ya existieran se ven en Home como una nota más.

- Cada uno tiene **estado** (In corso, In pausa, Raggiunto), **fecha límite** (sale en el
  calendario mientras esté en curso), **aviso** a las 9:00 (el mismo día, un día, una semana o un
  mes antes; se mueve con la fecha) y **pasos** (su checklist), que dan el avance. La fila
  «Notifica» de cualquier nota sirve para otra hora o para repetirlo.
- En la lista, los en curso van primero y por fecha; la casilla lo da por alcanzado. En pausa o
  alcanzado, no avisa.
- En el registro: `kind: obiettivo`, `deadline`, `done`, `doneAt`, `paused` y el `remind` de
  siempre. Lógica en `lib/data/goals.dart`.

## Campo para copiar

Bloque **Da copiare** («+» dentro de una nota): un nombre (IBAN, código…), el contenido tal cual y
un botón que lo copia entero. También se copia desde la tarjeta de Home si es lo primero de la
nota. `kind: copy`, con `label` y `text`.

## Importar de Notion

Impostazioni › Dati e backup › **Importa da Notion**, con el ZIP que da Notion en «Esporta ›
Markdown e CSV» (o un `.md` suelto). Sin red ni cuenta: todo se lee en el dispositivo
(`lib/data/notion.dart`).

- Cada página es una nota y todas van a una carpeta «Notion»; una subpágina queda enlazada
  («Collegato») a la de arriba. Importar dos veces duplica.
- Se traen el texto (sin negritas ni títulos: la app es de texto simple), las casillas, las
  tablas, las imágenes del ZIP y el código, como campo para copiar.
- Una base de datos es una nota con su tabla (200 filas como mucho); sus páginas entran si tienen
  contenido propio.

## Transcripción de audios (TinyASR y Whisper)

Dos motores, los dos en el dispositivo, sin red ni cuenta; en la web no hay ninguno.

**[TinyASR](https://github.com/dkaraush/tinyasr)** (Telegram, Apache 2.0) es el de por defecto:
39 MB, con italiano, español e inglés. Va en `packages/tinyasr` (Rust, por FFI) y
`lib/voice/tinyasr_engine_io.dart`.

- **Hace falta [rustup](https://rustup.rs) para compilar la app y para `flutter test`**: el hook
  del paquete compila la librería. La versión de Rust está fijada y rustup la baja sola.
- Los modelos se bajan de Hugging Face, de una revisión fija y comprobados con SHA-256.
- Una sola lengua por audio: con «Automatica» se detecta en el primer minuto con voz.
- El binario sale idéntico desde cualquier carpeta; sin eso, Shorebird no dejaría publicar parches.
- Quien ya tenía Whisper Base lo conserva hasta que elija otro.

Errores por cada 100 palabras, medidos en un Mac M5 con 227 grabaciones de FLEURS (125 en español
y 102 en italiano; con ruido, 60 de cada una con ruido rosa a 10 dB; largo, todas seguidas, unos
26 minutos):

| | TinyASR es / it | Whisper Base es / it |
|---|---|---|
| Limpio | 5,3 / 5,2 | 12,2 / 19,2 |
| Con ruido | 7,2 / 6,7 | 19,2 / 22,4 |
| Audio largo | 5,4 / 5,3 | 19,2 / 26,6 |

**Whisper** queda como opción: [whisper.cpp](https://github.com/ggml-org/whisper.cpp) en el dispositivo, vía
[`whisper_ggml`](https://pub.dev/packages/whisper_ggml) (`lib/voice/whisper_engine_io.dart`;
en la web, `whisper_engine_stub.dart`).

- Debajo de cada audio, **Trascrivi**: el texto va en un bloque nuevo justo después del
  audio, que queda marcado (`transcribed`). Así se busca, sale en la tarjeta y entra en el
  campo de la nota. Sin las marcas de Whisper (`[BLANK_AUDIO]`, `(musica)`).
- **El modelo no va dentro de la app**: la primera vez se pregunta si bajarlo (Hugging
  Face, comprobado con SHA-256) y se guarda en la carpeta de la app. Impostazioni ›
  *Trascrizione*: TinyASR (39 MB, por defecto) o Whisper Tiny (78 MB), Base (148 MB) o
  Small (488 MB), y la lengua (automática, italiano, español, inglés). Es
  de cada dispositivo, como la IA local.
- Con el modelo listo, **lo que se graba se transcribe solo** (en la nota y
  el «Audio» del «+»).
- Los m4a/ogg se pasan a WAV de 16 kHz con FFmpeg (`ffmpeg_kit_flutter_new_min`, que va con
  el paquete). En Linux usa el `ffmpeg` del sistema y para compilar hace falta
  `libjson-glib-dev`.
- whisper.cpp lleva su propio ggml, aparte del de llama.cpp: en Android, dentro de
  `libwhisper.so` (cargada con ámbito local); en Apple, en su propio framework.
- `android/build.gradle.kts` hace que el plugin compile con el NDK de la app (él pide
  otro, 29.x).
- **Es código nativo: llega con una release completa, no con un parche.**

## Cambiar de teléfono

En el móvil, **Impostazioni › Telefono nuovo**:

1. En el teléfono nuevo: «Questo è il telefono nuovo». Muestra un QR.
2. En el viejo: «Passa a un telefono nuovo», escanea el QR y confirma con huella / PIN.

Los dos en la misma Wi-Fi. El viejo manda todas las notas (con sus sellos, también lo borrado)
y lo que lo hace principal: su identidad, los dispositivos enlazados, las personas con las que
compartes y el buzón del servidor de reenvío. El nuevo lo adopta, así que los ordenadores
enlazados siguen sincronizando sin volver a escanear nada. Todo va cifrado con una clave que
solo viaja en el QR. El viejo se queda una copia de las notas, sin enlaces, y ofrece borrarla.
El backup automático hay que volver a activarlo en el nuevo (su contraseña no viaja).

## Actualizaciones (Shorebird)

[Shorebird](https://shorebird.dev) manda **parches de código Dart** a la app ya instalada en
Android, Windows y macOS: se actualiza sola, sin descargar otro APK ni otro instalador. Linux y
web no reciben parches. Lo de la app está en `lib/updates/` (sobre
[`shorebird_code_push`](https://pub.dev/packages/shorebird_code_push)); el `app_id` está en
`shorebird.yaml`, que viaja dentro de la app como asset (no es secreto). `auto_update: false`:
las comprobaciones las hace la app, no el motor.

**Cómo llega una corrección**

- **Android y macOS se publican desde el Mac**: `tool/publicar.sh parche` (parche de código
  Dart sobre la última release de cada plataforma) y `tool/publicar.sh release <build>` (release
  completa, cuando cambia algo nativo; builds 4001 en adelante). Un parche solo vale para una
  release compilada en la misma máquina: por eso release y parches de estas dos plataformas
  salen del mismo sitio.
- **Windows** no se compila en el Mac: cada push a `main` que toque `lib/` o el `pubspec` lanza
  `.github/workflows/patch.yml`, que parchea la última release de Windows (hecha en CI) en la vía
  estable.
- **La release completa es a mano** (Actions › Release › Run workflow): APK, app de macOS
  y app de Windows registrados en Shorebird (`shorebird release android|macos|windows`),
  más Linux y web. Hace falta
  cuando cambia algo que un parche no lleva: código nativo, plugins, permisos, iconos,
  assets o la versión de Flutter (fijada en `FLUTTER_VERSION`). Si un push toca algo así, el
  flujo del parche falla a propósito y lo dice.
- Release y parche se compilan igual (Android solo arm64); si no, Shorebird ve diferencias
  nativas.
- Las instalaciones de escritorio anteriores a la primera release con Shorebird no reciben
  parches: hay que instalar esa release una vez a mano.
- Los assets no viajan en un parche: la versión web que sirve el móvil en la red local se
  queda en la de la release.
- Necesita el secreto `SHOREBIRD_TOKEN` del repo: `shorebird tokens create` y
  `gh secret set SHOREBIRD_TOKEN`.

**En la app**

- Mira si hay parche al arrancar y al volver a la app (como mucho cada 30 min), lo baja solo
  y lo deja para el siguiente arranque. Nunca reinicia por su cuenta.
- Lo cuenta el aviso «Aggiornamento pronto», arriba, con la X y, en Android, **Riavvia**:
  guarda las notas y `MainActivity` (canal `app.pnote/restart`) abre la app de nuevo y
  termina el proceso, que es lo que hace entrar el parche. En Windows y macOS, **Riavvia**
  abre una copia nueva de la app (en macOS con `open`) y cierra la actual.
- Impostazioni › Aggiornamenti dice qué parche corre y deja buscar a mano.
- En depuración, `flutter run`/`flutter build`, Linux y web no hace nada.

```bash
shorebird releases list                       # qué versiones hay y con qué parches
shorebird patch android --release-version latest -- --target-platform=android-arm64
shorebird patch macos --release-version latest   # o windows
shorebird preview                             # probar una release o un parche
```

## Versiones completas (instaladores)

Para lo que un parche no lleva, y para Linux. La app mira al arrancar y cada 6 h si hay un
instalador más nuevo que ella; si lo hay sale «Nuova versione disponibile» y, solo al pulsar
**Aggiorna**, lo descarga, lo comprueba y lo instala encima (también en Impostazioni ›
Aggiornamenti). Código en `lib/updates/release_*.dart`.

- Los instaladores están en `pparce/pirecord-releases`, sin código: solo las
  descargas. `latest.json` dice qué hay para cada plataforma, con tamaño y SHA-256, y va
  **firmado** (Ed25519): sin firma válida no se instala nada.
- La clave privada está solo en `~/.config/pirecord/firma-descargas.key` del Mac que publica
  (`dart run tool/descargas.dart clave` la crea). **Haz una copia**: si se pierde, las apps
  instaladas no aceptan más versiones y hay que reinstalarlas a mano.
- **Windows**: el instalador en silencio, que vuelve a abrir la app. **Linux**: sustituye su
  carpeta y se relanza. **Android**: el instalador del sistema, que pide confirmar. **macOS**:
  [Sparkle](https://sparkle-project.org) (`appcast.xml`), porque la app va en sandbox.

```bash
tool/publicar.sh release 4002      # APK y DMG en build/publicar
tool/publicar.sh descargas 4002    # los publica; Windows y Linux se mantienen como estaban

# Linux y Windows, cada uno en su equipo (preparación y pruebas en PENDIENTES.md):
tool/publicar.sh linux 4003        # o windows; deja el paquete en build/publicar
tool/publicar.sh descargas 4003    # las demás plataformas se mantienen como estaban
```

El número de cada plataforma tiene que ser el que lleva compilado el instalador: si se publica
con uno mayor, la app ofrecería la misma versión una y otra vez.

## Arquitectura

```
lib/
  core/hlc.dart              reloj lógico híbrido (sellos comparables entre dispositivos)
  data/record.dart           registro CRDT: "último en escribir gana" por campo; ids; orden fraccionario
  data/store.dart            almacén + registro de cambios con secuencia local
  data/vault.dart            cifrado en reposo (ChaCha20-Poly1305; clave en llavero o derivada de contraseña)
  data/exchange.dart         formato .pnote: exportar, importar, duplicar
  data/notes.dart            dominio: objetos (nota, lista, task, tabla, imagen, widget), bloques, espacios, widgets
  sync/secure_channel.dart   saludo autenticado + canal cifrado
  sync/sync_service.dart     estrella con el móvil en el centro; enlace, reconexión, cambios en vivo y buzón
  sync/relay_client.dart     conexión con el servidor de reenvío (túneles, buzón y acceso)
  sync/share_service.dart    notas compartidas con otras personas (invitaciones y cambios en vivo)
  sync/mailbox.dart          sobres sellados para un dispositivo desconectado
  sync/lan_server_io.dart    servidor WebSocket (y app web) en el puerto 47820
  sync/pairing.dart          contenido del QR
  sync/server_link.dart      QR del servidor (/connetti): dirección y código de admin
  voice/                     dictado (speech_to_text) e intérprete de órdenes (italiano y lo básico en español)
  ai/                        modelo local (llama.cpp): descarga, carga y órdenes → JSON → acción
  ui/                        pantallas del diseño
relay/                       servidor de reenvío ciego (Dart puro) + página /connetti; Dockerfile en la raíz
dokploy/pirecord/            plantilla de Dokploy (imagen de GHCR)
```

**Sincronización.** Topología en estrella: el móvil abre un servidor WebSocket en la red local y
el escritorio y la web solo hablan con él. Un cambio en el escritorio va al móvil, y el móvil lo
reenvía a los demás. Si los dos están abiertos, el cambio llega al momento; si no, cada uno
sigue en local y al reconectar se piden "todo lo tuyo con secuencia mayor que N". La fusión
es campo a campo con sellos HLC, así que es conmutativa e idempotente: da igual el orden en que
lleguen los cambios o que lleguen repetidos. Los borrados son marcas, de modo que también se
propagan.

**Seguridad.**

| Dónde | Qué |
| --- | --- |
| En reposo, móvil | Clave aleatoria de 256 bits en Keychain / Keystore; la app se abre con huella, cara o PIN |
| Notas protegidas | «⋯ › Proteggi la nota»: la tarjeta sale difuminada con un ojo tachado y se abre solo con huella, cara o PIN (o la contraseña del dispositivo). Es de cada dispositivo de la persona; no viaja al compartir |
| Carpetas, categorías y widgets protegidos | Protegerlos tapa también sus notas; abrir la carpeta o el widget, o elegir la categoría en Home, pide la huella una vez y las destapa hasta que la app pasa más de un minuto en segundo plano o se bloquea |
| En reposo, escritorio y web | Clave de datos en el llavero del sistema (escritorio enlazado sin contraseña; en macOS, el Llavero clásico del usuario, porque el de protección de datos exige firma de un equipo de Apple) o envuelta con PBKDF2-HMAC-SHA256 (310 000 iteraciones; 120 000 en la web) a partir de la contraseña |
| En tránsito | Saludo tipo Noise KK: `DH(efímeras) ‖ DH(estáticas) ‖ secreto del QR` → HKDF-SHA256 → una clave por sentido; ChaCha20-Poly1305 con contador de 64 bits (un mensaje repetido, reordenado o manipulado corta la sesión) |
| Enlace | El QR lleva la clave pública del dispositivo y un secreto de 32 bytes que nunca pasa por la red; el móvil fija la clave al aprobar. Sin el secreto, quien esté en la misma red no puede meterse en medio |
| Revocar | En el móvil, *Scollega*: el dispositivo recibe el aviso y ya no puede volver a conectar |

## Pruebas

- `test/secure_channel_test.dart`: sesión cifrada, nada va en claro, clave no fijada, secreto de
  QR distinto y trama repetida.
- `test/sync_service_test.dart`: enlace por QR, cambios en vivo satélite → móvil → otro satélite,
  trabajo sin conexión y convergencia, edición concurrente, revocación y que sin aprobación no se enlaza.
- `test/lan_test.dart`: lo mismo con WebSockets reales y el servidor del móvil sirviendo la web.
- `test/relay_sync_test.dart`: por internet con el servidor real. Enlace por QR, cambios en vivo,
  buzón en los dos sentidos con el otro apagado, y que en el disco del servidor solo hay texto cifrado.
- `test/mailbox_test.dart`: solo el destinatario abre un sobre; no se puede desviar ni manipular.
- `relay/test/`: el buzón sobrevive a reinicios y solo lo recibe quien tiene el token (`cd relay && dart test`).
- `test/crdt_test.dart` y `test/intent_test.dart`: reloj, fusión, orden, widgets y órdenes de voz.
- `test/inbox_test.dart`: bandeja de avisos (lo que salió con la app cerrada, leer, borrar, campanita).
- `test/projects_test.dart`: avance, lo vinculado, fecha límite en el calendario.
- `test/tinyasr_test.dart`: la librería de TinyASR; con `--dart-define=TINYASR=/carpeta`, también
  con el modelo y audio de verdad.
- `test/transcriber_test.dart`: limpieza del texto de Whisper y dónde va lo transcrito.
- `test/recurring_test.dart`: avisos que se repiten (y lo que se programa en el sistema),
  series de los hábitos, objetivos e importación de Notion.
- Lo esencial también pasa compilado a JavaScript:
  `flutter test --platform chrome test/secure_channel_test.dart test/sync_service_test.dart test/crdt_test.dart test/intent_test.dart`.
- Capturas a 390×844 para comparar con el diseño (se saltan por defecto):
  `flutter test test/screens --run-skipped --update-goldens`.

## Límites conocidos

- **«+» › Documento** (solo móvil) usa el escáner del sistema: ML Kit en Android, a través de
  Google Play Services (sin registrar la app ni clave de API), y VisionKit en iOS. En un Android
  sin Play Services no hay escáner: avisa y abre la cámara normal. Cada página es una imagen de
  la nota (2200 px como mucho, JPEG).
- Sin servidor de reenvío configurado, solo hay sincronización en la red local.
- **El móvil solo recoge y reparte cambios con la app abierta**: en iOS el sistema la duerme
  en segundo plano, y no hay notificaciones push. Mientras tanto los cambios esperan en el buzón.
- Cualquiera que conozca la dirección del servidor puede usar sus buzones (sin leer los
  ajenos). El tope de 2 GB protege el disco; no hay clave de acceso.
- **Web servida por el móvil (http, red local)**: el navegador no da micrófono fuera de un
  contexto seguro, así que ahí las órdenes se escriben. La web servida por el servidor (https)
  sí lo tiene. El almacén va en `localStorage` (unos 5 MB): con
  muchas imágenes se llena, y Ajustes no lo avisa todavía (solo queda en `Store.saveError`).
- Se fusiona **por bloque**: si se edita el mismo párrafo, la misma lista de verificación o la
  misma tabla en dos dispositivos sin conexión, gana la última edición de ese bloque entero.
  Bloques distintos y campos distintos se fusionan sin perder nada.
- Un solo móvil principal por grupo de dispositivos.
- La contraseña del escritorio y la web no se puede recuperar: si se pierde, se restablece el
  dispositivo y se vuelve a enlazar al móvil para recuperar los datos.
- El intérprete de voz funciona por reglas (italiano y lo básico en español). Lo que no
  entiende lo guarda como nota.
# pnote
