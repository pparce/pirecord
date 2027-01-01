# Pendientes: compilar y publicar Linux y Windows

Plan para seguirlo **en el propio equipo** (Linux x64 o Windows x64), con Claude Code o a
mano. En ese equipo, dile a Claude:

> Lee PENDIENTES.md y haz la parte de este sistema.

**Para Claude:** responde en español. Haz solo la sección de tu sistema, marca las casillas al
comprobarlas y anota lo que haya fallado. Publicar es público y no se deshace: enseña antes
los resultados de las pruebas y espera el visto bueno.

## Dónde estamos (1-1-2027)

| Plataforma | Publicada | Estado |
|---|---|---|
| Android | 4103 | Hecho. «Aggiorna» probado en un móvil real |
| macOS | 4103 | Hecho. Actualización probada con una copia de la app |
| Linux | 4203 | Hecho, compilada en GitHub y probada en Arch. Falta ver «Aggiorna» con la próxima |
| Windows | ninguna | **Pendiente**: un número por encima del último publicado |

- Este repo es público, así que GitHub Actions es gratis: Actions › Release › Run workflow (sin
  Android ni macOS) compila Linux y Windows como alternativa a hacerlo en cada equipo. Windows
  necesita el secreto `SHOREBIRD_TOKEN`. Salen numerados desde la 4201; se bajan con
  `gh release download`, se prueban y se publican con `tool/publicar.sh descargas <build> <carpeta>`
  desde un equipo que tenga la clave de firma.
- Los instaladores van a <https://github.com/pparce/pirecord-releases> (público, sin código).
  La app mira ahí si hay versión nueva. Cómo funciona: README › «Versiones completas».
- El README no enlaza Windows hasta que se publique: poner entonces su enlace de
  `pirecord-releases/releases/latest/download/`.

## Reglas de los números

- Uno nuevo cada vez, mayor que **todos** los publicados en cualquier plataforma. Mira el
  último con `gh release list -R pparce/pirecord-releases` y ajusta los de este plan.
- `descargas` lleva el **mismo** número con el que se compiló. Con otro mayor, la app
  ofrecería la misma versión una y otra vez.
- No publiques desde dos equipos a la vez: cada publicación parte de la anterior.

## Preparación (en los dos)

- [ ] `gh auth login` con la cuenta `pparce`, y `gh repo clone pparce/pirecord`.
- [ ] Flutter **3.47.9** (`flutter --version`), la misma que en el resto.
- [ ] Rust con [rustup](https://rustup.rs): la app compila TinyASR (`packages/tinyasr`). La versión
      exacta la baja sola. En Arch: `sudo pacman -S --needed rustup`.
- [ ] La clave de firma, copiada del Mac a la misma ruta dentro de la carpeta personal:
      `~/.config/pirecord/firma-descargas.key` (en Windows,
      `C:\Users\<usuario>\.config\pirecord\firma-descargas.key`). Llévala por el gestor de
      contraseñas o un USB; **nunca** por el repo, un chat o un correo.
      **No ejecutes `descargas.dart clave` si falta**: crearía otra distinta, que las apps
      instaladas no aceptan.
- [ ] En Linux, `chmod 600 ~/.config/pirecord/firma-descargas.key`.
- [ ] `flutter pub get` y `flutter test`. En el Mac pasan 165 (cuatro se omiten). Si después
      `git status` no está limpio, mira qué ha cambiado antes de seguir.
      Las capturas de `test/screens` se hicieron en el Mac: si solo fallan esas por el
      dibujo de las letras, anótalo y sigue; no las regeneres desde aquí.

## Linux (Arch / Omarchy)

- [ ] Herramientas:
      ```bash
      sudo pacman -S --needed base-devel git github-cli curl unzip clang cmake ninja pkgconf \
        gtk3 xz libsecret jsoncpp json-glib gstreamer gst-plugins-base gst-plugins-good
      flutter doctor
      ```
- [x] Primera versión publicada: la 4203.
- [ ] Para la siguiente, compilar con un número por encima del último publicado, sin repetir:
      `tool/publicar.sh linux <build>` (o en GitHub Actions) y, con el visto bueno,
      `tool/publicar.sh descargas <build>`.
- [ ] Probar entonces la actualización: abrir la 4203. Tiene que salir «Nuova versione
      disponibile»; al pulsar **Aggiorna**, descarga, se cierra y vuelve a abrirse, con las
      notas en su sitio.

A tener en cuenta:

- El paquete compilado en Arch pide una glibc tan nueva como la de ese equipo: vale para Arch
  y Omarchy al día, pero puede no abrir en Ubuntu o Debian. Para esas, compilar en Ubuntu.
- `linux/CMakeLists.txt` compila con `-Werror`: un clang más nuevo que el del CI puede parar
  por un aviso. Arregla la causa antes que quitar la opción.
- Linux no recibe parches de Shorebird: cada cambio necesita una versión completa.

## Windows

- [ ] Herramientas: Git para Windows (los comandos van en **Git Bash**), Visual Studio 2022 con
      «Desarrollo para el escritorio con C++», [Inno Setup 6](https://jrsoftware.org/isinfo.php),
      GitHub CLI y [Shorebird](https://docs.shorebird.dev). Después, `shorebird login` y
      `flutter doctor`.
- [ ] Activar el modo de desarrollador de Windows (los plugins de Flutter usan enlaces
      simbólicos).
- [ ] Compilar primero una **4301 local** para actualizar desde ella, e instalarla con el
      `.exe` de `build/publicar` (se pone encima de la que haya, sin tocar las notas):
      ```bash
      tool/publicar.sh windows 4301
      ```
      Queda registrada en Shorebird aunque no se publique; no molesta.
- [ ] Comprobar: abre, las notas siguen ahí y el micrófono graba.
- [ ] Compilar la buena: `tool/publicar.sh windows 4302`.
- [ ] Con el visto bueno, publicar: `tool/publicar.sh descargas 4302`.
- [ ] Probar la actualización desde la 4301: **Aggiorna** descarga, instala en silencio y
      **vuelve a abrir la app sola** (es el `[Run]` con `WizardSilent` de
      `windows/installer/pirecord.iss`, aún sin probar). Después, Ajustes dirá 4302.

A tener en cuenta:

- Sin certificado de firma, SmartScreen avisa al abrir el `.exe` bajado con el navegador:
  «Más información» › «Ejecutar de todas formas».
- Un parche solo vale para una release compilada en la misma máquina. Desde la 4302, los de
  Windows salen de este equipo:
  `shorebird patch windows --release-version latest --track stable --allow-asset-diffs --no-confirm`.

## Al terminar

- [ ] Marcar aquí lo hecho y actualizar la tabla; commit y push.
- [ ] Comprobar que los cuatro enlaces de descarga del README funcionan.
- [ ] Si Windows se publica desde su equipo y no con Actions: quitar el lanzamiento automático de
      `.github/workflows/patch.yml` (haría parches de Windows que no corresponden a esa release) y actualizar «Actualizaciones (Shorebird)» del README.
