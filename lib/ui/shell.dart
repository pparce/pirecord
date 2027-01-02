import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/services.dart' show HapticFeedback, SystemNavigator;
import 'package:image_picker/image_picker.dart';

import '../ai/local_model.dart';
import '../app_state.dart';
import '../data/exchange.dart' show duplicateNotes;
import '../data/habits.dart';
import '../data/notes.dart';
import '../data/payments.dart';
import '../data/record.dart';
import '../data/store.dart';
import '../notify/ghost_alerts.dart';
import '../notify/notifications.dart';
import '../sync/sync_service.dart';
import 'audio.dart';
import 'calendar_screen.dart';
import 'cards.dart';
import 'comments_ui.dart' show CommentFocus;
import 'common.dart';
import 'goals_screen.dart';
import 'drawing.dart';
import 'ghost_ui.dart';
import 'home_filters.dart';
import 'inbox_ui.dart';
import 'icons.dart';
import 'folder_ui.dart';
import 'note_lock.dart';
import 'obj_actions.dart';
import 'object_screen.dart';
import 'project_ui.dart' show createProjectFlow;
import 'reminder_ui.dart';
import 'scope.dart';
import 'settings_screen.dart';
import 'share_ui.dart'
    show
        acceptInvite,
        showShareSheet,
        showShareManySheet,
        showSpaceShareSheet,
        spaceShareLabel;
import 'side_menu.dart';
import 'state_view.dart';
import 'theme.dart';
import 'transcribe_ui.dart' show autoTranscribe;
import 'voice_screen.dart';
import 'widget_screen.dart';

/// Esqueleto con la barra inferior: Home, Calendario, Obiettivi y el menú, y al
/// lado la mini barra con «+» y el micrófono.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  final _space = ValueNotifier<String?>(null);

  /// El día elegido en el calendario (el «+» crea el evento ahí).
  final _calDay = ValueNotifier<DateTime>(dayOf(DateTime.now()));

  void _go(int tab) => setState(() => _tab = tab);

  /// En pantalla ancha, Impostazioni se abre en la ventana centrada, como una nota.
  void _openSettings() {
    final pane = DetailPane.instance;
    if (pane.wide) {
      pane.value = DetailPane.settings;
    } else {
      _go(3);
    }
  }

  DateTime? _lastBack;

  /// «Atrás»: desde otra pestaña, a Home; en Home, hay que pulsarlo dos veces
  /// seguidas para salir. (Si se están seleccionando notas, eso lo resuelve Home.)
  void _back() {
    if (SideMenu.open.value) {
      SideMenu.close();
      return;
    }
    final pane = DetailPane.instance;
    if (pane.value != null) {
      // Primero atrás dentro de la ventana (p. ej. una sección de
      // Impostazioni); luego se cierra.
      final nav = pane.navigator.currentState;
      if (nav != null && nav.canPop()) {
        nav.pop();
      } else {
        pane.close();
      }
      return;
    }
    if (_tab != 0) {
      _go(0);
      return;
    }
    if (!_fabVisible.value) return; // seleccionando: Home quita la selección
    final now = DateTime.now();
    final last = _lastBack;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      // Al salir, lo protegido que se había destapado se vuelve a tapar.
      NoteLock.relock();
      SystemNavigator.pop();
      return;
    }
    _lastBack = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Premi di nuovo indietro per uscire'),
          duration: Duration(seconds: 2),
        ),
      );
  }

  @override
  void initState() {
    super.initState();
    // Al entrar (o al volver tras bloquear), sin nota abierta a la derecha.
    DetailPane.instance.close();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Escritorio recién creado con «Ho già Pirecord sul telefono»: directo al QR.
      final app = context.app;
      if (app.pairOnStart) {
        app.pairOnStart = false;
        await Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const ShowPairCodeScreen()));
      }
      if (mounted) await _offerAi();
    });
    Notifications.tapped.addListener(_openTapped);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _alerts = context.app.reminders.fired.listen(_alertQueue.add);
      _openTapped();
    });
  }

  StreamSubscription<Obj>? _alerts;

  @override
  void dispose() {
    _alerts?.cancel();
    Notifications.tapped.removeListener(_openTapped);
    super.dispose();
  }

  /// Avisos que llegan con la app abierta: de uno en uno, en el centro.
  late final _alertQueue = _AlertQueue((o) async {
    if (!mounted) return;
    final open = await showReminderAlert(context, o);
    if (mounted) context.app.reminders.inbox.readNote(o.id);
    if (open && mounted && context.store.obj(o.id) != null) {
      await openObject(context, o.id);
    }
  });

  /// Se tocó una notificación del sistema: abrir su nota.
  void _openTapped() {
    final payload = Notifications.tapped.value;
    if (payload == null || !mounted) return;
    Notifications.tapped.value = null;
    if (payload.startsWith(GhostAlerts.payload)) {
      unawaited(
        showGhost(context, payload.substring(GhostAlerts.payload.length)),
      );
      return;
    }
    // «nota#comentario»: un comentario; se abre la nota en él.
    final [id, ...rest] = payload.split('#');
    context.app.reminders.inbox.readNote(id);
    if (rest.isNotEmpty) CommentFocus.pending.value = rest.first;
    if (context.store.obj(id) != null) unawaited(openObject(context, id));
  }

  /// La primera vez en este dispositivo: ¿descargar el modelo de IA local?
  Future<void> _offerAi() async {
    final ai = context.app.ai;
    await ai.init();
    if (!mounted || ai.status != AiStatus.unasked) return;
    final yes = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: C.surface2,
        title: const Text(
          'Intelligenza locale',
          style: TextStyle(fontSize: 17),
        ),
        content: Text(
          'Per capire meglio i comandi a voce, Pirecord può usare un piccolo modello di IA '
          'che funziona solo su questo dispositivo: niente cloud, niente account.\n\n'
          'Va scaricato una volta (${ai.model.label}): meglio con il Wi-Fi. '
          'Puoi cambiarlo quando vuoi in Impostazioni.',
          style: TextStyle(fontSize: 14, color: C.text3, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Non ora', style: TextStyle(color: C.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Scarica', style: TextStyle(color: C.accent)),
          ),
        ],
      ),
    );
    if (yes == true) {
      unawaited(ai.enable());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Download avviato: lo vedi in Impostazioni'),
          ),
        );
      }
    } else {
      await ai.disable();
    }
  }

  Future<void> _voice() async {
    final result = await Navigator.of(context).push<VoiceResult>(
      MaterialPageRoute(builder: (_) => VoiceScreen(space: _space.value)),
    );
    if (!mounted || result == null) return;
    if (result.message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.message!)));
    }
    if (result.search != null) {
      await openSearch(context, initial: result.search!);
    } else if (result.openId != null) {
      await openObject(context, result.openId!);
    }
  }

  /// Si se ve el «+» de la mini barra (no mientras se seleccionan notas).
  final _fabVisible = ValueNotifier<bool>(true);

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: SideMenuFrame(
        sections: _menu(context),
        footer: SideMenuItem(
          Ic.lockOutline,
          'Blocca',
          () => context.app.lock(),
        ),
        child: _layout(context),
      ),
    );
  }

  /// El menú lateral: las secciones (la actual, marcada), crear rápido y atajos.
  List<SideMenuSection> _menu(BuildContext context) {
    void create(String kind) => createKind(context, kind, space: _space.value);
    return [
      SideMenuSection('', [
        SideMenuItem(
          Ic.homeOutlined,
          'Home',
          () => _go(0),
          selected: _tab == 0,
        ),
        SideMenuItem(
          Ic.calendarMonthOutlined,
          'Calendario',
          () => _go(1),
          selected: _tab == 1,
        ),
        SideMenuItem(Ic.goal, 'Obiettivi', () => _go(2), selected: _tab == 2),
        SideMenuItem(
          Ic.settingsOutlined,
          'Impostazioni',
          _openSettings,
          selected: _tab == 3,
        ),
      ]),
      SideMenuSection('Nuovo', [
        SideMenuItem(Ic.notes, 'Nota', () => create(Kind.nota)),
        if (AppState.isHub)
          SideMenuItem(Ic.qr, 'Nota condivisa', () => create('condivisa')),
        SideMenuItem(Ic.checklist, 'Lista', () => create(Kind.lista)),
        SideMenuItem(Ic.checkBoxOutlined, 'Task', () => create(Kind.task)),
        SideMenuItem(Ic.project, 'Progetto', () => create(Kind.progetto)),
        SideMenuItem(Ic.goal, 'Obiettivo', () => create(Kind.obiettivo)),
        SideMenuItem(Ic.eventOutlined, 'Evento', () => create(Kind.evento)),
        SideMenuItem(Ic.bell, 'Notifica', () => create(Kind.notifica)),
        SideMenuItem(Ic.habit, 'Abitudine', () => create(Kind.abitudine)),
        SideMenuItem(Ic.drawing, 'Disegno', () => create(Kind.disegno)),
        if (canRecordAudio)
          SideMenuItem(Ic.voice, 'Audio', () => create(Kind.audio)),
      ]),
      SideMenuSection('Rapido', [
        SideMenuItem(Ic.micNoneRounded, 'Parla', _voice),
        SideMenuItem(Ic.searchRounded, 'Cerca', () => openSearch(context)),
      ]),
    ];
  }

  Widget _layout(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final pane = DetailPane.instance;
        final wide = box.maxWidth >= DetailPane.minWidth;
        pane.wide = wide;
        final main = _main(context);
        return ListenableBuilder(
          listenable: pane,
          builder: (context, _) {
            final id = wide ? pane.value : null;
            final w = box.maxWidth, h = box.maxHeight;
            // Lo abierto va en una ventana centrada sobre la lista oscurecida:
            // amplia para leer y escribir cómodo, sin ocupar toda la pantalla
            // ni quedarse en tamaño de móvil.
            final cardW = math.min(
              (w * DetailPane.widthFactor).clamp(
                DetailPane.minCardWidth,
                DetailPane.cardWidth,
              ),
              w - 48,
            );
            final cardH = math.min(DetailPane.cardHeight, h - 48);
            const d = Duration(milliseconds: 180);
            return Stack(
              children: [
                // La lista, siempre en el mismo sitio del árbol: abrir y cerrar
                // no le hace perder el estado (scroll, selección).
                Positioned.fill(child: main),
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: id == null,
                    child: AnimatedOpacity(
                      duration: d,
                      opacity: id == null ? 0 : 1,
                      child: GestureDetector(
                        onTap: pane.close,
                        child: const ColoredBox(color: Color(0x99000000)),
                      ),
                    ),
                  ),
                ),
                if (id != null)
                  Center(
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(id),
                      tween: Tween(begin: 0.96, end: 1),
                      duration: d,
                      curve: Curves.easeOutCubic,
                      builder: (context, v, child) =>
                          Transform.scale(scale: v, child: child),
                      child: Container(
                        width: cardW,
                        height: cardH,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: C.bg,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: C.borderStrong),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x80000000),
                              blurRadius: 40,
                              offset: Offset(0, 12),
                            ),
                          ],
                        ),
                        // Navegación propia: lo que se abre desde dentro (una
                        // sección de Impostazioni, una pantalla de la nota) se
                        // queda en la ventana.
                        child: Navigator(
                          key: pane.navigator,
                          onGenerateRoute: (_) => MaterialPageRoute(
                            builder: (context) => switch (id) {
                              DetailPane.settings => SettingsScreen(
                                key: const ValueKey(DetailPane.settings),
                                onClose: pane.close,
                              ),
                              DetailPane.filters => HomeFiltersScreen(
                                key: const ValueKey(DetailPane.filters),
                                onClose: pane.close,
                              ),
                              DetailPane.newWidget => WidgetEditorScreen(
                                key: const ValueKey(DetailPane.newWidget),
                                onClose: pane.close,
                              ),
                              _
                                  when context.store.obj(id)?.kind ==
                                      Kind.widget =>
                                WidgetEditorScreen(
                                  key: ValueKey(id),
                                  id: id,
                                  onClose: pane.close,
                                ),
                              _ => ObjectScreen(
                                key: ValueKey(id),
                                id: id,
                                onClose: pane.close,
                              ),
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _main(BuildContext context) {
    return Scaffold(
      // La barra va por encima del contenido; las listas acaban con un hueco
      // (MediaQuery.padding.bottom) para que lo último no quede debajo.
      extendBody: true,
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _tab,
          children: [
            HomePage(space: _space, fabVisible: _fabVisible),
            CalendarPage(
              space: _space,
              day: _calDay,
              spacePicker: _HeaderActions(space: _space),
            ),
            GoalsPage(space: _space),
            const SettingsScreen(embedded: true),
          ],
        ),
      ),
      bottomNavigationBar: ValueListenableBuilder<bool>(
        valueListenable: _fabVisible,
        builder: (context, visible, _) => _FloatingBar(
          tab: _tab,
          onTab: _go,
          // El «+» siempre; solo se esconde en Home mientras se seleccionan
          // notas (la barra de selección ocupa su sitio).
          showAdd: _tab != 0 || visible,
          onAdd: switch (_tab) {
            1 => () => createEvent(
              context,
              day: _calDay.value,
              space: _space.value,
            ),
            2 => () => createGoalFlow(context, space: _space.value),
            _ => () => createObject(
              context,
              space: _space.value,
              onVoice: _voice,
            ),
          },
        ),
      ),
    );
  }
}

/// Medidas de las barras flotantes.
abstract final class _Bar {
  static const height = 64.0;
  static const margin = 12.0; // con el borde de la pantalla (o del sistema)
  static const side = 16.0;
  static const inset = 8.0; // aire entre el borde de la píldora y lo de dentro
  static const item = 52.0;
  static const gap = 10.0; // entre la barra y la mini barra
}

/// Al pie, dos píldoras flotantes de cristal oscuro, separadas de los bordes: la
/// barra con las secciones (la activa sobre una píldora más clara) y, a su
/// derecha, el «+» solo en su píldora, que entra y sale según haga falta. El
/// micrófono está dentro del menú del «+».
class _FloatingBar extends StatelessWidget {
  const _FloatingBar({
    required this.tab,
    required this.onTab,
    required this.showAdd,
    required this.onAdd,
  });
  final int tab;
  final ValueChanged<int> onTab;
  final bool showAdd;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    Widget item(int i, IconGlyph icon, IconGlyph active, String label) {
      final on = tab == i;
      return Semantics(
        button: true,
        selected: on,
        label: label,
        child: InkWell(
          onTap: () => onTab(i),
          customBorder: const StadiumBorder(),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: _Bar.item,
            height: _Bar.height - _Bar.inset * 2,
            decoration: ShapeDecoration(
              color: on ? const Color(0x1FFFFFFF) : const Color(0x00FFFFFF),
              shape: const StadiumBorder(),
            ),
            child: Ico(
              on ? active : icon,
              size: 24,
              color: on ? C.text : C.muted,
            ),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: _Bar.margin),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _Bar.side),
        child: SizedBox(
          height: _Bar.height,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Glass(
                child: Padding(
                  padding: const EdgeInsets.all(_Bar.inset),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      item(0, Ic.homeOutlined, Ic.homeRounded, 'Home'),
                      item(
                        1,
                        Ic.calendarMonthOutlined,
                        Ic.calendarMonthRounded,
                        'Calendario',
                      ),
                      item(2, Ic.goal, Ic.goal, 'Obiettivi'),
                      // Sin punto: el estado de conexión con otros dispositivos se ve en
                      // Impostazioni (un punto aquí parecía algo pendiente).
                      // El menú lateral (Impostazioni está dentro).
                      Semantics(
                        button: true,
                        selected: tab == 3,
                        label: 'Menu',
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: SideMenu.toggle,
                          customBorder: const StadiumBorder(),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: _Bar.item,
                            height: _Bar.height - _Bar.inset * 2,
                            decoration: ShapeDecoration(
                              color: tab == 3
                                  ? const Color(0x1FFFFFFF)
                                  : const Color(0x00FFFFFF),
                              shape: const StadiumBorder(),
                            ),
                            child: Center(
                              child: BurgerIcon(
                                color: tab == 3 ? C.text : C.muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // El «+», solo a la derecha; entra y sale según haga falta (el
              // micrófono está en su menú).
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: showAdd
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(width: _Bar.gap),
                          // Sin márgenes: el botón es la píldora entera, de la
                          // altura de la barra.
                          _Glass(
                            child: _RoundAction(
                              icon: Ic.addRounded,
                              label: 'Nuovo',
                              onTap: onAdd,
                            ),
                          ),
                        ],
                      )
                    : const SizedBox(height: _Bar.height),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Píldora de cristal translúcido: deja ver, desenfocado, lo que pasa por
/// debajo, con un borde claro fino y un brillo suave arriba.
class _Glass extends StatelessWidget {
  const _Glass({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    // Sombra suave para que flote sobre las tarjetas.
    decoration: const ShapeDecoration(
      shape: StadiumBorder(),
      shadows: [
        BoxShadow(
          color: Color(0x66000000),
          blurRadius: 24,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: ClipPath(
      clipper: const ShapeBorderClipper(shape: StadiumBorder()),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: DecoratedBox(
          decoration: const ShapeDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x9930333B), Color(0x8018191E)],
            ),
            shape: StadiumBorder(side: BorderSide(color: Color(0x2EFFFFFF))),
          ),
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ),
    ),
  );
}

/// El «+» de la mini barra: un círculo de la altura de la barra, sin márgenes;
/// el cristal de [_Glass] es su fondo y se pulsa entero.
class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconGlyph icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: SizedBox.square(
        dimension: _Bar.height,
        child: Ico(icon, size: 30, color: C.text),
      ),
    ),
  );
}

/// Una casilla de la cuadrícula de «añadir» (nueva nota y «+» dentro de una nota).
class NewTile extends StatelessWidget {
  const NewTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconGlyph icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0x0FFFFFFF),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: Color(0x14FFFFFF)),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Ico(icon, color: C.text, size: 24),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: C.text2),
          ),
        ],
      ),
    ),
  );
}

/// La nota abierta en el panel de la derecha, cuando la ventana es ancha
/// (escritorio, web en el ordenador). Hay un solo Shell: basta con uno.
class DetailPane extends ValueNotifier<String?> {
  DetailPane._() : super(null);
  static final instance = DetailPane._();

  /// Desde este ancho, notas e Impostazioni se abren en una ventana centrada
  /// sobre la lista en vez de a pantalla completa.
  static const minWidth = 900.0;

  /// Lo que se abre en la ventana en vez de una nota: Impostazioni.
  static const settings = ':settings';

  /// Y un widget nuevo (el editor, sin id todavía).
  static const newWidget = ':new-widget';

  /// Y los filtros de Home (cuáles se ven, su orden y las categorías).
  static const filters = ':filters';

  /// La ventana: el 62 % del ancho, entre 720 y 1000 px, y hasta 1000 de alto.
  static const widthFactor = 0.62;
  static const minCardWidth = 720.0;
  static const cardWidth = 1000.0;
  static const cardHeight = 1000.0;

  /// Lo pone el Shell al maquetar.
  bool wide = false;

  /// La navegación de dentro de la ventana; nueva cada vez que se abre otra cosa.
  GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();

  @override
  set value(String? v) {
    if (v != super.value) navigator = GlobalKey<NavigatorState>();
    super.value = v;
  }

  void close() => value = null;
}

/// Gestionar los filtros de Home: en pantalla ancha, en la ventana centrada,
/// como Impostazioni. Desde una carpeta abierta (que ya es una ventana con su
/// propia navegación) se queda dentro de ella.
void openHomeFilters(BuildContext context) {
  final nav = Navigator.of(context);
  final pane = DetailPane.instance;
  if (pane.wide && nav == Navigator.of(context, rootNavigator: true)) {
    pane.value = DetailPane.filters;
    return;
  }
  nav.push(MaterialPageRoute(builder: (_) => const HomeFiltersScreen()));
}

Future<void> openObject(BuildContext context, String id) async {
  final o = context.store.obj(id);
  if (o == null) return;
  // Protegida: antes, la huella o la contraseña.
  if (!await NoteLock.unlock(context, o)) return;
  if (!context.mounted) return;
  if (o.kind == Kind.cartella) {
    await openFolder(context, id);
    return;
  }
  final pane = DetailPane.instance;
  if (pane.wide) {
    // Si se abre desde una hoja (la búsqueda) o un diálogo, se cierra: la nota
    // queda a la derecha de la lista.
    Navigator.of(context).popUntil((r) => r.isFirst);
    pane.value = id;
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => o.kind == Kind.widget
          ? WidgetEditorScreen(id: id)
          : ObjectScreen(id: id),
    ),
  );
}

/// Crear un objeto nuevo: el menú del «+», en cuadrícula, con «Parla» a lo ancho
/// debajo (para dictar en lugar de elegir).
Future<void> createObject(
  BuildContext context, {
  String? space,
  VoidCallback? onVoice,
}) async {
  final options = [
    (Kind.nota, Ic.notes, Kind.label(Kind.nota)),
    // Compartir es cosa del móvil principal.
    if (AppState.isHub) ('condivisa', Ic.qr, 'Condivisa'),
    ('fantasma', Ic.ghost, 'Fantasma'),
    (Kind.lista, Ic.checklist, Kind.label(Kind.lista)),
    (Kind.task, Ic.checkBoxOutlined, Kind.label(Kind.task)),
    (Kind.progetto, Ic.project, Kind.label(Kind.progetto)),
    (Kind.obiettivo, Ic.goal, Kind.label(Kind.obiettivo)),
    (Kind.cartella, Ic.folderOutlined, Kind.label(Kind.cartella)),
    (Kind.evento, Ic.eventOutlined, Kind.label(Kind.evento)),
    (Kind.notifica, Ic.bell, Kind.label(Kind.notifica)),
    (Kind.abitudine, Ic.habit, Kind.label(Kind.abitudine)),
    (Kind.pagamento, Ic.paymentsOutlined, Kind.label(Kind.pagamento)),
    (Kind.tabella, Ic.tableChartOutlined, Kind.label(Kind.tabella)),
    (Kind.immagine, Ic.photoLibraryOutlined, 'Immagini'),
    if (ImagePicker().supportsImageSource(ImageSource.camera))
      ('foto', Ic.photoCameraOutlined, 'Foto'),
    if (canScanDocuments) ('documento', Ic.documentScan, 'Documento'),
    (Kind.disegno, Ic.drawing, Kind.label(Kind.disegno)),
    if (canRecordAudio) (Kind.audio, Ic.voice, Kind.label(Kind.audio)),
    (Kind.widget, Ic.gridViewOutlined, Kind.label(Kind.widget)),
  ];
  final kind = await showModalBottomSheet<String>(
    context: context,
    // Con cuatro filas no cabe en la altura por defecto (9/16 de la pantalla):
    // tan alta como haga falta y, en pantallas bajas, desplazable.
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 4, 4, 12),
              child: Eyebrow('Nuovo'),
            ),
            GridView.extent(
              // Casillas de ~96 px: 4 por fila en el móvil, más y más pequeñas en
              // escritorio.
              maxCrossAxisExtent: 96,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.95,
              children: [
                for (final (k, icon, label) in options)
                  NewTile(
                    icon: icon,
                    label: label,
                    onTap: () => Navigator.pop(context, k),
                  ),
              ],
            ),
            if (onVoice != null) ...[
              const SizedBox(height: 14),
              // A lo ancho, bajo la cuadrícula: dictar en lugar de elegir.
              Semantics(
                button: true,
                label: 'Parla',
                excludeSemantics: true,
                child: SizedBox(
                  height: 52,
                  child: Material(
                    color: C.text,
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => Navigator.pop(context, 'voce'),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Ico(Ic.micNoneRounded, color: C.bg, size: 22),
                          SizedBox(width: 8),
                          Text(
                            'Parla',
                            style: TextStyle(
                              color: C.bg,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
  if (kind == 'voce') {
    onVoice?.call();
    return;
  }
  if (kind == null || !context.mounted) return;
  await createKind(context, kind, space: space);
}

/// Crea un objeto de tipo [kind] (o «foto») y lo abre.
Future<void> createKind(
  BuildContext context,
  String kind, {
  String? space,
}) async {
  final store = context.store;
  if (kind == Kind.evento) {
    await createEvent(context, space: space);
    return;
  }
  if (kind == Kind.pagamento) {
    // Mensual desde hoy; importe y día se ponen en la nota.
    final o = store.createPayment(
      '',
      amount: 0,
      start: DateTime.now(),
      space: space,
    );
    await openObject(context, o.id);
    return;
  }
  if (kind == Kind.notifica) {
    // Primero cuándo; si no se elige, no se crea nada. Luego, el texto.
    final r = await pickReminder(context);
    final at = r?.at;
    if (at == null || !context.mounted) return;
    final o = store.createObj(Kind.notifica, space: space);
    store.setReminder(o.id, at);
    await openObject(context, o.id);
    return;
  }
  if (kind == Kind.progetto) {
    await createProjectFlow(context, space: space);
    return;
  }
  if (kind == Kind.cartella) {
    final name = await askText(
      context,
      title: 'Nuova cartella',
      hint: 'Casa, Documenti, Viaggio…',
    );
    if (name == null || name.trim().isEmpty) return;
    store.createObj(Kind.cartella, title: name.trim(), space: space);
    return;
  }
  if (kind == 'fantasma') {
    await composeGhost(context);
    return;
  }
  if (kind == 'condivisa') {
    // Directo a la cámara: el QR de quien me comparte; sus notas llegan solas.
    await acceptInvite(context, scan: true);
    return;
  }
  if (kind == Kind.abitudine) {
    // Cada día; los días, la notificación y el nombre se ponen en la nota.
    final o = store.createHabit('', space: space);
    await openObject(context, o.id);
    return;
  }
  if (kind == Kind.obiettivo) {
    await createGoalFlow(context, space: space);
    return;
  }
  if (kind == Kind.widget) {
    final pane = DetailPane.instance;
    if (pane.wide) {
      pane.value = DetailPane.newWidget;
      return;
    }
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const WidgetEditorScreen()));
    return;
  }
  if (kind == Kind.disegno) {
    // Directo al lienzo; si se sale sin dibujar nada, no queda nota vacía.
    final o = store.createObj(Kind.disegno, space: space);
    final b = store.addBlock(o.id, BlockKind.drawing);
    await openDrawing(context, b.id);
    if (store.blockOf(b.id)?.strokes.isEmpty ?? true) store.deleteObj(o.id);
    return;
  }
  if (kind == Kind.audio) {
    // Primero se graba; sin grabación no se crea nada.
    final data = await recordAudio(context);
    if (data == null) return;
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final o = store.createObj(
      Kind.audio,
      title:
          'Registrazione ${two(now.day)}/${two(now.month)} '
          '${two(now.hour)}:${two(now.minute)}',
      space: space,
    );
    final b = store.addBlock(o.id, BlockKind.audio, data: data);
    if (context.mounted) autoTranscribe(context, store, b.id);
    return;
  }
  if (kind == Kind.immagine || kind == 'foto' || kind == 'documento') {
    // Primero se eligen (una o varias); sin ninguna no se crea nada. «Documento»:
    // el escáner del sistema, una imagen por página.
    final o = store.createObj(Kind.immagine, space: space);
    final n = await addImages(
      context,
      o.id,
      camera: kind == 'foto',
      document: kind == 'documento',
    );
    if (n == 0) {
      store.deleteObj(o.id);
      return;
    }
    if (context.mounted) await openObject(context, o.id);
    return;
  }
  final o = store.createObj(
    kind,
    space: space,
    extra: kind == Kind.task ? {'done': false, 'priority': 1} : const {},
  );
  switch (kind) {
    case Kind.lista:
      store.addBlock(o.id, BlockKind.checklist, data: {'items': const []});
    case Kind.tabella:
      store.addBlock(
        o.id,
        BlockKind.table,
        data: {
          'rows': [
            ['', '', ''],
            ['', '', ''],
          ],
        },
      );
  }
  if (context.mounted) await openObject(context, o.id);
}

// ---------------------------------------------------------------------------- Home

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.space,
    required this.fabVisible,
    this.folder,
    this.onOpen,
  });
  final ValueNotifier<String?> space;
  final ValueNotifier<bool> fabVisible;

  /// Dentro de una carpeta: solo sus notas, con su cabecera (nombre, «+», ⋯).
  /// Sin carpeta, Home: las notas que están en una carpeta no salen sueltas.
  final String? folder;

  /// Cómo se abre una nota (dentro de la carpeta, en su propia ventana).
  final ValueChanged<String>? onOpen;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String _filter = 'all';

  /// Notas seleccionadas (pulsación larga). Con alguna, la cabecera pasa a ser la
  /// barra de acciones y tocar una nota la marca en vez de abrirla.
  final _selected = <String>{};
  bool get _selecting => _selected.isNotEmpty;

  final _scroll = ScrollController();
  Timer? _autoScroll;
  double _autoSpeed = 0;

  /// Arrastre en vivo: la nota que se mueve y el orden que se ve mientras tanto
  /// (las demás se apartan al pasar por encima). Al soltar se guarda.
  String? _dragging;
  List<String>? _preview;

  /// La carpeta sobre la que está la nota arrastrada: al soltar, entra en ella.
  String? _dropFolder;
  Timer? _cooldown;
  (String, String)? _pendingHover;

  /// Claves estables por nota: una tarjeta que cambia de columna conserva su
  /// estado (y el arrastre en curso), y puede animar el salto.
  final _tileKeys = <String, GlobalKey>{};

  void _hover(String dragged, String target) {
    final pv = _preview;
    if (_dragging != dragged || pv == null || dragged == target) return;
    // Encima de una carpeta: no se aparta; se ilumina y, al soltar, la nota
    // (y las demás seleccionadas) entra en ella.
    final store = context.store;
    if (store.obj(target)?.kind == Kind.cartella &&
        store.obj(dragged)?.kind != Kind.cartella) {
      if (_dropFolder != target) {
        HapticFeedback.selectionClick();
        setState(() => _dropFolder = target);
      }
      return;
    }
    if (_dropFolder != null) setState(() => _dropFolder = null);
    // Tras un salto, un respiro: la tarjeta que se apartó no debe volver a
    // cambiarse con la que se arrastra en el mismo gesto. Lo que llegue mientras,
    // se aplica al acabar (el dedo puede haberse quedado quieto encima).
    if (_cooldown?.isActive ?? false) {
      _pendingHover = (dragged, target);
      return;
    }
    final l = [...pv];
    final from = l.indexOf(dragged), to = l.indexOf(target);
    if (from < 0 || to < 0) return;
    l
      ..removeAt(from)
      ..insert(to, dragged);
    _cooldown = Timer(const Duration(milliseconds: 140), () {
      final p = _pendingHover;
      _pendingHover = null;
      if (p != null && mounted) _hover(p.$1, p.$2);
    });
    HapticFeedback.selectionClick();
    setState(() => _preview = l);
  }

  /// La nota arrastrada sale de encima de [target].
  void _leave(String target) {
    if (_dropFolder == target) setState(() => _dropFolder = null);
  }

  void _finishDrag(Store store, List<Obj> items) {
    _endDrag();
    _cooldown?.cancel();
    _pendingHover = null;
    final moved = _dragging, pv = _preview, folder = _dropFolder;
    setState(() {
      _dragging = null;
      _preview = null;
      _dropFolder = null;
    });
    if (moved == null || pv == null) return;
    if (folder != null) {
      _intoFolder(store, {moved, ..._selected}, folder);
      return;
    }
    if (listEquals(pv, [for (final o in items) o.id])) return;
    store.placeObj([for (final id in pv) ?store.obj(id)], moved);
  }

  @override
  void dispose() {
    _autoScroll?.cancel();
    _cooldown?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _setSelected(void Function(Set<String>) change) {
    setState(() => change(_selected));
    // El «+» no pinta nada mientras se selecciona.
    widget.fabVisible.value = !_selecting;
  }

  void _toggle(String id) =>
      _setSelected((s) => s.contains(id) ? s.remove(id) : s.add(id));

  void _clearSelection() => _setSelected((s) => s.clear());

  /// Al arrastrar cerca del borde de arriba o de abajo, la lista se desplaza.
  void _onDrag(Offset global) {
    final h = MediaQuery.sizeOf(context).height;
    final pad = MediaQuery.paddingOf(context);
    const zone = 96.0;
    final top = pad.top + zone, bottom = h - pad.bottom - zone;
    _autoSpeed = global.dy < top
        ? -((top - global.dy) / zone).clamp(0.2, 1.0) * 14
        : global.dy > bottom
        ? ((global.dy - bottom) / zone).clamp(0.2, 1.0) * 14
        : 0;
    if (_autoSpeed == 0) {
      _autoScroll?.cancel();
      _autoScroll = null;
    } else {
      _autoScroll ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
        if (!_scroll.hasClients) return;
        final pos = _scroll.position;
        final to = (pos.pixels + _autoSpeed).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        );
        if (to != pos.pixels) _scroll.jumpTo(to);
      });
    }
  }

  void _endDrag() {
    _autoScroll?.cancel();
    _autoScroll = null;
  }

  /// Compartir desde la selección (una nota o varias juntas), en el móvil
  /// principal, que es el que comparte. Los widgets no se comparten.
  VoidCallback? _shareSelected(Store store) {
    if (!AppState.isHub) return null;
    final ids = [
      for (final id in _selected)
        if (store.obj(id) case final o? when o.kind != Kind.widget) o.id,
    ];
    if (ids.isEmpty) return null;
    return () async {
      _clearSelection();
      if (ids.length == 1) {
        await showShareSheet(context, ids.single);
      } else {
        await showShareManySheet(context, ids);
      }
    };
  }

  Future<void> _pinSelected(Store store) async {
    final objs = [for (final id in _selected) ?store.obj(id)];
    final pin = !objs.every((o) => o.pinned);
    for (final o in objs) {
      store.setPinned(o.id, pin);
    }
    _clearSelection();
  }

  Future<void> _moveSelected(Store store) async {
    final cats = {
      for (final id in _selected)
        if (store.obj(id) case final o?) store.liveCategory(o),
    };
    final picked = await pickCategory(
      context,
      current: cats.length == 1 ? cats.first : null,
    );
    if (picked == null || !mounted) return;
    for (final id in _selected) {
      store.setCategory(id, picked.isEmpty ? null : picked);
    }
    _clearSelection();
  }

  /// Mete [ids] en la carpeta [folder] (o las saca, con `null`).
  void _intoFolder(Store store, Iterable<String> ids, String? folder) {
    final moved = [
      for (final id in ids)
        if (store.obj(id) case final o? when o.kind != Kind.cartella) o.id,
    ];
    for (final id in moved) {
      store.setFolder(id, folder);
    }
    _clearSelection();
    if (moved.isEmpty) return;
    final name = folder == null ? null : store.obj(folder)?.title;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            folder == null
                ? (moved.length == 1
                      ? 'Fuori dalla cartella'
                      : '${moved.length} note fuori dalla cartella')
                : '${moved.length == 1 ? 'Spostata' : '${moved.length} note spostate'}'
                      ' in «${name == null || name.isEmpty ? 'Cartella' : name}»',
          ),
        ),
      );
  }

  /// «⋯» de la selección: fijar, categoría, proteger y «Blocca ora».
  Future<void> _moreSelected(Store store) async {
    final objs = [for (final id in _selected) ?store.obj(id)];
    if (objs.isEmpty) return;
    final allPinned = objs.every((o) => o.pinned);
    final allLocked = objs.every((o) => o.locked);
    final canLockNow = objs.any((o) => NoteLock.isOpen(store, o));
    final n = objs.length;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: Ico(
                allPinned ? Ic.pushPin : Ic.pushPinOutlined,
                size: 20,
                color: C.text2,
              ),
              title: Text(allPinned ? 'Togli da fissate' : 'Fissa in alto'),
              onTap: () => Navigator.pop(sheet, 'pin'),
            ),
            ListTile(
              leading: Ico(Ic.labelOutline, size: 20, color: C.text2),
              title: const Text('Sposta in categoria'),
              onTap: () => Navigator.pop(sheet, 'cat'),
            ),
            ListTile(
              leading: Ico(
                allLocked ? Ic.lockOpen : Ic.lockOutline,
                size: 20,
                color: C.text2,
              ),
              title: Text(
                allLocked
                    ? 'Togli la protezione'
                    : n == 1
                    ? 'Proteggi'
                    : 'Proteggi le $n note',
              ),
              subtitle: allLocked
                  ? null
                  : Text(
                      'Si aprono solo con impronta, volto, PIN o password',
                      style: TextStyle(fontSize: 12, color: C.muted),
                    ),
              onTap: () => Navigator.pop(sheet, 'lock'),
            ),
            if (canLockNow)
              ListTile(
                leading: Ico(Ic.lockOutline, size: 20, color: C.text2),
                title: const Text('Blocca ora'),
                subtitle: Text(
                  'Già viste: tornano nascoste finché non le sblocchi',
                  style: TextStyle(fontSize: 12, color: C.muted),
                ),
                onTap: () => Navigator.pop(sheet, 'lockNow'),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'pin':
        await _pinSelected(store);
      case 'cat':
        await _moveSelected(store);
      case 'lock':
        _clearSelection();
        await NoteLock.toggleMany(context, objs);
      case 'lockNow':
        NoteLock.lockNow(store, objs);
        _clearSelection();
    }
  }

  Future<void> _folderSelected(Store store) async {
    final picked = await pickFolder(context, current: widget.folder);
    if (picked == null || !mounted) return;
    _intoFolder(store, _selected, picked.isEmpty ? null : picked);
  }

  Future<void> _deleteSelected(Store store) async {
    final n = _selected.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: C.surface2,
        title: Text(
          n == 1 ? 'Eliminare la nota?' : 'Eliminare $n note?',
          style: const TextStyle(fontSize: 17),
        ),
        content: Text(
          'Spariscono anche dagli altri dispositivi collegati.',
          style: TextStyle(fontSize: 14, color: C.text3),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Annulla', style: TextStyle(color: C.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Elimina', style: TextStyle(color: C.danger)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final gone = store.deleteObjs(_selected.toList());
    _clearSelection();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(n == 1 ? 'Nota eliminata' : '$n note eliminate'),
          // Con acción, un SnackBar se queda fijo hasta tocarlo; este se va solo.
          persist: false,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: 'Annulla',
            textColor: C.accent,
            onPressed: () => store.restore(gone),
          ),
        ),
      );
  }

  bool _matches(Store store, Obj o) => matchesHomeFilter(store, o, _filter);

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return ListenableBuilder(
      listenable: Listenable.merge([store, widget.space, context.sync]),
      builder: (context, _) {
        final space = widget.space.value;
        // Solo los filtros que se eligieron ver (Impostazioni de la barra).
        final hidden = hiddenHomeFilters(store);
        final cats = [
          for (final c in store.categories)
            if (!hidden.contains('cat:${c.id}')) c,
        ];
        final filters = [
          ('all', 'Tutto'),
          for (final (id, label, _) in homeFilters)
            if (!hidden.contains(id)) (id, label),
        ];
        // El elegido se borró u ocultó (aquí o en otro dispositivo): a «Tutto».
        if (_filter != 'all' &&
            !filters.any((f) => f.$1 == _filter) &&
            !cats.any((c) => 'cat:${c.id}' == _filter)) {
          _filter = 'all';
        }
        // Como en el diseño: en «Tutto» los task se ven a través de sus widgets (si hay
        // alguno); sueltos, en el filtro «Task».
        final taskWidget = store.objects.any(
          (o) => o.kind == Kind.widget && o.source == Kind.task,
        );
        final folder = widget.folder;
        final items = folder != null
            ? [
                for (final o in store.folderItems(folder))
                  if (_matches(store, o)) o,
              ]
            : (store.objects
                  .where((o) => space == null || o.space == space)
                  .where((o) => store.liveFolder(o) == null)
                  .where((o) => _matches(store, o))
                  .where(
                    (o) =>
                        _filter != 'all' || !taskWidget || o.kind != Kind.task,
                  )
                  .toList()
                ..sort(Notes.compareObjs));

        final bottom = MediaQuery.paddingOf(context).bottom;
        final pv = _preview;
        final shown = pv == null
            ? items
            : () {
                final byId = {for (final o in items) o.id: o};
                return [
                  for (final id in pv) ?byId[id],
                  ...items.where((o) => !pv.contains(o.id)),
                ];
              }();
        _tileKeys.removeWhere((id, _) => store.obj(id) == null);
        // En escritorio y web: notas con cambios que el móvil aún no confirma.
        final pendingSync = context.sync.pendingObjects;
        // Lo seleccionado que ya no existe (borrado en otro dispositivo) sale.
        if (_selected.any((id) => store.obj(id) == null)) {
          _selected.removeWhere((id) => store.obj(id) == null);
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => widget.fabVisible.value = !_selecting,
          );
        }
        return PopScope(
          canPop: !_selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _clearSelection();
          },
          child: Constrained(
            maxWidth: 900,
            child: CustomScrollView(
              controller: _scroll,
              slivers: [
                // La barra se va al bajar y vuelve al subir, siguiendo el dedo
                // (como la barra flotante nativa de Material, sin encajes).
                SliverPersistentHeader(
                  floating: true,
                  delegate: _HomeBar(
                    extent: _HomeBar.height,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 28, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: _HomeBar.top,
                            child: _selecting
                                ? _SelectionBar(
                                    count: _selected.length,
                                    allPinned: _selected.every(
                                      (id) => store.obj(id)?.pinned ?? false,
                                    ),
                                    onClose: _clearSelection,
                                    onAll: () => _setSelected(
                                      (s) => s.addAll(items.map((o) => o.id)),
                                    ),
                                    onPin: () => _pinSelected(store),
                                    onMove: () => _moveSelected(store),
                                    onFolder: () => _folderSelected(store),
                                    onMore: () => _moreSelected(store),
                                    onDelete: () => _deleteSelected(store),
                                    onShare: _shareSelected(store),
                                  )
                                : folder != null
                                ? FolderHeader(id: folder)
                                : Row(
                                    children: [
                                      const Expanded(
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: HomeLogo(),
                                        ),
                                      ),
                                      const SyncStatus(),
                                      const SizedBox(width: 8),
                                      _HeaderActions(space: widget.space),
                                    ],
                                  ),
                          ),
                          const SizedBox(height: 16),
                          _FilterBar(
                            filters: filters,
                            cats: cats,
                            selected: _filter,
                            onSelect: (id) {
                              setState(() => _filter = id);
                              // Categoría protegida: al elegirla, la huella
                              // destapa todas sus notas.
                              if (id.startsWith('cat:')) {
                                NoteLock.unlockCategory(
                                  context,
                                  id.substring(4),
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (folder == null && !_selecting)
                  const SliverToBoxAdapter(child: GhostStrip()),
                // Sin notas: el aviso, centrado en lo que queda de pantalla.
                if (items.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: bottom + 24),
                      child: folder != null
                          ? const StateView(
                              title: 'Cartella vuota',
                              subtitle:
                                  'Trascina qui una nota da Home, o selezionane '
                                  'alcune e tocca «Sposta in cartella».',
                            )
                          : _filter.startsWith('cat:')
                          ? const _EmptyCategory()
                          : const _Empty(),
                    ),
                  )
                else
                  SliverPadding(
                    // Hueco final: las barras flotantes no tapan lo último.
                    padding: EdgeInsets.fromLTRB(16, 4, 16, bottom + 24),
                    // Virtual: cada columna es una lista perezosa; solo se
                    // construyen las tarjetas que se ven (y un margen).
                    sliver: SliverLayoutBuilder(
                      builder: (context, c) {
                        final n = masonryColumnCount(c.crossAxisExtent);
                        final cols = masonryColumns([
                          for (final o in shown) _weight(store, o),
                        ], n);
                        Widget tile(int i) {
                          final o = shown[i];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _NoteTile(
                              key: _tileKeys.putIfAbsent(o.id, GlobalKey.new),
                              id: o.id,
                              pinned: o.pinned,
                              selected: _selected.contains(o.id),
                              unsynced: pendingSync.contains(o.id),
                              onPickUp: () {
                                HapticFeedback.selectionClick();
                                _dragging = o.id;
                                _preview = [for (final x in shown) x.id];
                                if (!_selected.contains(o.id)) {
                                  _toggle(o.id);
                                } else {
                                  setState(() {});
                                }
                              },
                              onDrag: _onDrag,
                              onHover: (dragged) => _hover(dragged, o.id),
                              onLeave: () => _leave(o.id),
                              dropTarget: _dropFolder == o.id,
                              onDragEnd: () => _finishDrag(store, items),
                              child: ObjCard(
                                store: store,
                                obj: o,
                                onOpen: _selecting
                                    ? () => _toggle(o.id)
                                    : widget.onOpen != null
                                    ? () => widget.onOpen!(o.id)
                                    : () => openObject(context, o.id),
                              ),
                            ),
                          );
                        }

                        return SliverCrossAxisGroup(
                          slivers: [
                            for (var k = 0; k < n; k++) ...[
                              if (k > 0)
                                const SliverConstrainedCrossAxis(
                                  maxExtent: 10,
                                  sliver: SliverToBoxAdapter(),
                                ),
                              SliverCrossAxisExpanded(
                                flex: 1,
                                sliver: SliverList.builder(
                                  itemCount: cols[k].length,
                                  itemBuilder: (context, j) => tile(cols[k][j]),
                                  // Al reordenar, cada tarjeta conserva su
                                  // estado (y se desliza a su sitio nuevo).
                                  findChildIndexCallback: (key) {
                                    final j = cols[k].indexWhere(
                                      (i) => _tileKeys[shown[i].id] == key,
                                    );
                                    return j < 0 ? null : j;
                                  },
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  double _weight(Store store, Obj o) {
    final blocks = store.blocksOf(o.id);
    if (o.kind == Kind.widget) return 4;
    if (o.kind == Kind.cartella) return 2.5;
    if (blocks.isEmpty) return 1.5;
    final b = blocks.first;
    return switch (b.kind) {
      BlockKind.checklist => 2 + b.items.length.clamp(0, 5) * 0.6,
      BlockKind.table => 2 + b.rows.length.clamp(0, 4) * 0.6,
      BlockKind.image => 3,
      BlockKind.drawing => 3,
      BlockKind.audio => 2,
      _ => 2 + (b.text.length / 60).clamp(0, 3),
    };
  }
}

/// Una tarjeta de la pantalla principal. Mantener pulsada la selecciona y, sin
/// soltar, se arrastra: al pasar por encima de otra, las demás se apartan y la
/// lista se reordena en vivo. Cuando cambia de sitio, se desliza hasta él.
class _NoteTile extends StatelessWidget {
  const _NoteTile({
    super.key,
    required this.id,
    required this.pinned,
    required this.selected,
    this.unsynced = false,
    required this.onPickUp,
    required this.onDrag,
    required this.onHover,
    required this.onDragEnd,
    this.onLeave,
    this.dropTarget = false,
    required this.child,
  });
  final String id;

  /// La nota arrastrada sale de encima.
  final VoidCallback? onLeave;

  /// Es una carpeta y hay una nota encima: al soltar, entra.
  final bool dropTarget;
  final bool pinned;
  final bool selected;

  /// Con cambios hechos aquí que el móvil aún no ha confirmado.
  final bool unsynced;
  final VoidCallback onPickUp;
  final ValueChanged<Offset> onDrag;
  final ValueChanged<String> onHover;
  final VoidCallback onDragEnd;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final card = Stack(
      children: [
        child,
        if (unsynced && !selected)
          Positioned(
            top: 10,
            right: pinned ? 30 : 10,
            child: Tooltip(
              message: 'Non ancora sul telefono',
              child: Ico(Ic.cloudUploadOutlined, size: 14, color: C.muted),
            ),
          ),
        if (pinned && !selected)
          Positioned(
            top: 10,
            right: 10,
            child: Ico(Ic.pushPin, size: 14, color: C.accent),
          ),
        if (dropTarget)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: C.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: C.accent, width: 2),
                ),
              ),
            ),
          ),
        if (selected) ...[
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: C.accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: C.accent, width: 2),
                ),
              ),
            ),
          ),
          // Arriba a la derecha, donde no tapa la etiqueta de la tarjeta.
          Positioned(
            top: 8,
            right: 8,
            child: CircleAvatar(
              radius: 10,
              backgroundColor: C.accent,
              child: Ico(Ic.check, size: 14, color: C.bg),
            ),
          ),
        ],
      ],
    );
    return _Slide(
      child: LayoutBuilder(
        builder: (context, c) => DragTarget<String>(
          // Al entrar otra nota por encima, se aparta (no hace falta soltarla).
          onWillAcceptWithDetails: (d) {
            if (d.data != id) onHover(d.data);
            return false;
          },
          onLeave: (_) => onLeave?.call(),
          builder: (context, _, _) => LongPressDraggable<String>(
            data: id,
            onDragStarted: onPickUp,
            onDragUpdate: (d) => onDrag(d.globalPosition),
            onDragEnd: (_) => onDragEnd(),
            feedback: Material(
              type: MaterialType.transparency,
              child: SizedBox(
                width: c.maxWidth,
                child: Transform.scale(
                  scale: 1.04,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black,
                          blurRadius: 24,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
            // El hueco donde caerá: la tarjeta, apenas visible.
            childWhenDragging: Opacity(
              opacity: 0.18,
              child: IgnorePointer(child: card),
            ),
            child: card,
          ),
        ),
      ),
    );
  }
}

/// Cuando su sitio en la lista cambia, el hijo no salta: se desliza desde donde
/// estaba hasta el sitio nuevo. El sitio se mide en el contenido (no en la
/// pantalla), así que hacer scroll no lo mueve.
class _Slide extends StatefulWidget {
  const _Slide({required this.child});
  final Widget child;

  @override
  State<_Slide> createState() => _SlideState();
}

class _SlideState extends State<_Slide> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Offset? _last;
  Offset _from = Offset.zero;

  Offset get _shift => _from * (1 - Curves.easeOutCubic.transform(_anim.value));

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _measure() {
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    final scroll = Scrollable.maybeOf(context);
    final anchor = scroll?.context.findRenderObject() as RenderBox?;
    if (box == null ||
        scroll == null ||
        anchor == null ||
        !box.attached ||
        !box.hasSize) {
      return;
    }
    final pos =
        box.localToGlobal(Offset.zero, ancestor: anchor) +
        Offset(0, scroll.position.pixels);
    final last = _last;
    _last = pos;
    if (last == null || (last - pos).distance < 1) return;
    // Desde donde se veía (sitio anterior + lo que le quedaba de deslizarse).
    _from = last + _shift - pos;
    _anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, child) =>
          Transform.translate(offset: _shift, child: child),
      child: widget.child,
    );
  }
}

/// La cabecera mientras hay notas seleccionadas.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.count,
    required this.allPinned,
    required this.onClose,
    required this.onAll,
    required this.onPin,
    required this.onMove,
    required this.onDelete,
    this.onFolder,
    this.onShare,
    required this.onMore,
  });

  /// Más acciones: fijar, categoría, proteger, «Blocca ora».
  final VoidCallback onMore;

  /// Meter lo seleccionado en una carpeta.
  final VoidCallback? onFolder;
  final int count;
  final bool allPinned;
  final VoidCallback onClose;
  final VoidCallback onAll;
  final VoidCallback onPin;
  final VoidCallback onMove;
  final VoidCallback onDelete;

  /// Si lo seleccionado se puede compartir.
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      RoundButton(icon: Ic.close, tooltip: 'Fine', onTap: onClose),
      const SizedBox(width: 12),
      // Tocar el número selecciona todo (no cabe otro botón en un móvil).
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: Tooltip(
            message: 'Seleziona tutto',
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onAll,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '$count',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      if (onShare case final share?) ...[
        RoundButton(icon: Ic.share, tooltip: 'Condividi', onTap: share),
        const SizedBox(width: 6),
      ],
      if (onFolder case final folder?) ...[
        RoundButton(
          icon: Ic.folderOutlined,
          tooltip: 'Sposta in cartella',
          onTap: folder,
        ),
        const SizedBox(width: 6),
      ],
      RoundButton(icon: Ic.deleteOutline, tooltip: 'Elimina', onTap: onDelete),
      const SizedBox(width: 6),
      // Fissare, categoría y protección: en el menú (no caben todos en un móvil).
      RoundButton(icon: Ic.moreHoriz, tooltip: 'Altro', onTap: onMore),
    ],
  );
}

class _EmptyCategory extends StatelessWidget {
  const _EmptyCategory();

  @override
  Widget build(BuildContext context) => const StateView(
    title: 'Nessuna nota in questa categoria',
    subtitle: 'Tieni premuta una nota e scegli «Sposta in una categoria».',
  );
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => const StateView(
    title: 'Niente qui per ora',
    subtitle:
        'Tocca «+» e poi «Parla»: di\' «È finito il pane» o «Giovedì alle 10 '
        'dentista».',
  );
}

/// Columnas de la rejilla de notas: 2 en móvil, 3 en pantallas anchas.
int masonryColumnCount(double width) => width > 700 ? 3 : 2;

/// Reparte las tarjetas (por su índice) en [n] columnas: cada una a la más
/// corta según un peso estimado, como en el diseño. Con pesos y no con alturas
/// medidas, el reparto se sabe sin construir las tarjetas (y así la lista puede
/// ser perezosa).
List<List<int>> masonryColumns(List<double> weights, int n) {
  final cols = List.generate(n, (_) => <int>[]);
  final heights = List.filled(n, 0.0);
  for (var i = 0; i < weights.length; i++) {
    var best = 0;
    for (var k = 1; k < n; k++) {
      if (heights[k] < heights[best]) best = k;
    }
    cols[best].add(i);
    heights[best] += weights[i];
  }
  return cols;
}

// ---------------------------------------------------------------------------- Cerca

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.query});
  final ValueNotifier<String> query;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  late final _ctrl = TextEditingController(text: widget.query.value);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.query.addListener(_external);
  }

  void _external() {
    if (_ctrl.text != widget.query.value) _ctrl.text = widget.query.value;
    setState(() {});
  }

  @override
  void dispose() {
    widget.query.removeListener(_external);
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final q = _ctrl.text.trim().toLowerCase();
        final words = q
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .toList();
        final results = words.isEmpty
            ? <Obj>[]
            : (store.objects.where((o) {
                final t = store.searchText(o);
                return words.every(t.contains);
              }).toList()..sort(
                (a, b) => b.rec.updatedMillis.compareTo(a.rec.updatedMillis),
              ));
        return Constrained(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              MediaQuery.viewInsetsOf(context).bottom +
                  MediaQuery.paddingOf(context).bottom +
                  24,
            ),
            children: [
              const Text(
                'Cerca',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: C.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: C.border),
                ),
                child: Row(
                  children: [
                    Ico(Ic.search, size: 18, color: C.muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        focusNode: _focus,
                        // Sin texto, el teclado sale ya; con una búsqueda
                        // dictada, se ven primero los resultados.
                        autofocus: widget.query.value.isEmpty,
                        onChanged: (v) {
                          widget.query.value = v;
                        },
                        style: const TextStyle(fontSize: 15),
                        decoration: const InputDecoration(
                          hintText: 'Titoli, testo, tag…',
                        ),
                      ),
                    ),
                    if (_ctrl.text.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          _ctrl.clear();
                          widget.query.value = '';
                        },
                        child: Ico(Ic.close, size: 18, color: C.muted),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (words.isNotEmpty && results.isEmpty)
                StateView(
                  title: 'Nessun risultato',
                  subtitle: 'Prova con altre parole.',
                  // Al centro del hueco bajo el campo de búsqueda.
                  minHeight: MediaQuery.sizeOf(context).height * 0.55,
                ),
              for (final o in results)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ObjCard(
                    store: store,
                    obj: o,
                    onOpen: () => openObject(context, o.id),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------- sincronía

/// En escritorio y web: si lo de aquí ya lo tiene el móvil. Tocarlo da el detalle.
/// (En el móvil, que es el principal, no se muestra.)
class SyncStatus extends StatelessWidget {
  const SyncStatus({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = context.sync;
    if (sync.isHub) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final (icon, label, color) = syncSummary(sync);
        final wide = MediaQuery.sizeOf(context).width >= 600;
        return Semantics(
          button: true,
          label: 'Sincronizzazione: $label',
          child: Tooltip(
            message: label,
            child: Material(
              color: Colors.transparent,
              shape: StadiumBorder(side: BorderSide(color: C.borderAccent)),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => _details(context),
                child: SizedBox(
                  height: 40,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: wide ? 12 : 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Ico(icon, size: 18, color: color),
                        if (wide) ...[
                          const SizedBox(width: 8),
                          Text(
                            label,
                            style: TextStyle(fontSize: 13, color: C.text2),
                          ),
                        ] else if (sync.pendingCount > 0) ...[
                          const SizedBox(width: 4),
                          Text(
                            '${sync.pendingObjects.length}',
                            style: TextStyle(fontSize: 13, color: C.text2),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _details(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => ListenableBuilder(
      listenable: Listenable.merge([context.sync, context.store]),
      builder: (sheet, _) {
        final sync = context.sync;
        final store = context.store;
        final hub = sync.hub;
        final (icon, label, color) = syncSummary(sync);
        final online = hub != null && sync.isOnline(hub.id);
        final relay = sync.relay?.connected ?? false;
        final seen = sync.lastHubContact;
        final notes = [for (final id in sync.pendingObjects) ?store.obj(id)];
        Widget line(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 110,
                child: Text(k, style: TextStyle(fontSize: 13, color: C.muted)),
              ),
              Expanded(child: Text(v, style: const TextStyle(fontSize: 13))),
            ],
          ),
        );
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheet).height * 0.8,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              children: [
                Row(
                  children: [
                    Ico(icon, size: 22, color: color),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (hub == null)
                  Text(
                    'Questo dispositivo non è collegato a un telefono: le note '
                    'restano solo qui. Collegalo da Impostazioni.',
                    style: TextStyle(fontSize: 13, color: C.text3),
                  )
                else ...[
                  line('Telefono', hub.name),
                  line(
                    'Connessione',
                    online
                        ? 'Collegato ora: le modifiche arrivano subito'
                        : relay
                        ? 'Telefono non raggiungibile: le modifiche lo '
                              'aspettano cifrate sul server'
                        : 'Offline: le modifiche restano qui finché torna la '
                              'rete',
                  ),
                  line(
                    'Ultimo contatto',
                    seen == null
                        ? 'Mai'
                        : _ago(DateTime.fromMillisecondsSinceEpoch(seen)),
                  ),
                  line(
                    'Modifiche',
                    sync.pendingCount == 0
                        ? 'Tutte confermate dal telefono'
                        : '${sync.pendingCount} non ancora confermate'
                              '${sync.unsentCount > 0 ? ' (${sync.unsentCount} ancora da inviare)' : ''}',
                  ),
                  if (notes.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Eyebrow('Note non ancora sul telefono'),
                    const SizedBox(height: 4),
                    for (final o in notes.take(12))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Ico(
                          Ic.cloudUploadOutlined,
                          size: 18,
                          color: C.muted,
                        ),
                        title: Text(
                          o.title.isEmpty ? 'Senza titolo' : o.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () {
                          Navigator.pop(sheet);
                          openObject(context, o.id);
                        },
                      ),
                    if (notes.length > 12)
                      Text(
                        'e altre ${notes.length - 12}',
                        style: TextStyle(fontSize: 12, color: C.muted),
                      ),
                  ],
                  const SizedBox(height: 16),
                  const _SyncNowButton(),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inSeconds < 60) return 'adesso';
    if (d.inMinutes < 60) return '${d.inMinutes} min fa';
    if (d.inHours < 24) return '${d.inHours} h fa';
    return formatDate(t);
  }
}

/// «Sincronizza ora»: cierra la hoja y sincroniza en segundo plano; se sigue
/// usando la app y, al acabar, un aviso dice cómo ha ido. El estado va en el
/// servicio ([SyncService.syncing]): la píldora de arriba lo enseña mientras tanto.
class _SyncNowButton extends StatelessWidget {
  const _SyncNowButton();

  Future<void> _run(BuildContext context) async {
    final sync = context.sync;
    // El de la app, no el de la hoja: el aviso del final sale aunque se cierre.
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Sincronizzazione in corso: puoi continuare a lavorare.',
          ),
          duration: Duration(seconds: 2),
        ),
      );
    final ok = await sync.syncNow();
    final relay = sync.relay?.connected ?? false;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Sincronizzato con il telefono'
                : relay
                ? 'Telefono non raggiungibile: le modifiche lo aspettano '
                      'cifrate sul server'
                : 'Telefono non raggiungibile e server offline: riprova '
                      'quando torna la rete',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.sync.syncing;
    return WideButton(
      busy ? 'Sincronizzazione in corso…' : 'Sincronizza ora',
      onTap: busy ? null : () => _run(context),
    );
  }
}

/// Icono, texto y color del estado de la sincronización en un satélite.
(IconGlyph, String, Color) syncSummary(SyncService sync) {
  final hub = sync.hub;
  if (hub == null) return (Ic.linkOffRounded, 'Non collegato', C.muted);
  if (sync.syncing) return (Ic.syncRounded, 'Sincronizzazione…', C.accent);
  final online = sync.isOnline(hub.id);
  final relay = sync.relay?.connected ?? false;
  final pending = sync.pendingCount, unsent = sync.unsentCount;
  if (pending == 0) {
    return online
        ? (Ic.cloudDoneOutlined, 'Sincronizzato', C.accent)
        : (Ic.cloudDoneOutlined, 'Tutto sul telefono', C.text3);
  }
  if (online) return (Ic.syncRounded, 'Sincronizzazione…', C.accent);
  if (unsent == 0 && relay) {
    return (Ic.scheduleSendOutlined, 'In attesa del telefono', C.text3);
  }
  return (Ic.cloudOffOutlined, 'Non sincronizzato', C.danger);
}

// ---------------------------------------------------------------------------- Spazi

/// Crear un espacio. Devuelve su id, o `null` si se cancela.
Future<String?> createSpace(BuildContext context) async {
  final name = await askText(
    context,
    title: 'Nuovo spazio',
    hint: 'Lavoro, Casa…',
  );
  if (name == null || name.trim().isEmpty || !context.mounted) return null;
  final id = newSpaceId();
  context.store.put(id, {'type': 'space', 'name': name.trim()});
  return id;
}

/// Arriba a la derecha de Home: en qué espacio estás («Tutti» si en ninguno) y,
/// al tocarlo, cambiar de espacio, renombrarlo o crear otro.
/// Los filtros de Home: «Tutto» fijo al principio y «+» (nueva categoría) al
/// final; el resto (los tipos y las categorías propias) se ordena arrastrando,
/// y ese orden se sincroniza. Mantener pulsada una categoría sin moverla abre
/// renombrar / borrar.
/// La cabecera de inicio como barra flotante: de altura fija, se esconde al bajar
/// y vuelve al subir, pegada al dedo.
class _HomeBar extends SliverPersistentHeaderDelegate {
  const _HomeBar({required this.extent, required this.child});
  final double extent;
  final Widget child;

  /// Fila de arriba (logo y botones, o la barra de selección).
  static const top = 40.0;

  /// 28 arriba + fila + 16 + filtros (32) + 12 abajo.
  static const height = 28 + top + 16 + 32 + 12;

  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      SizedBox.expand(
        child: ColoredBox(color: C.bg, child: child),
      );

  @override
  bool shouldRebuild(_HomeBar old) => true;
}

class _FilterBar extends StatefulWidget {
  const _FilterBar({
    required this.filters,
    required this.cats,
    required this.selected,
    required this.onSelect,
  });
  final List<(String, String)> filters; // el primero es «Tutto»
  final List<Rec> cats;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  State<_FilterBar> createState() => _FilterBarState();
}

class _FilterBarState extends State<_FilterBar> {
  int? _from;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final (allId, allLabel) = widget.filters.first;
    final labels = <String, String>{
      for (final (id, label) in widget.filters.skip(1)) id: label,
      for (final c in widget.cats) 'cat:${c.id}': c['name'] as String? ?? '',
    };
    final order = store.filterOrder(labels.keys.toList());
    return SizedBox(
      height: 32,
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        buildDefaultDragHandles: false,
        header: Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Pill(
            allLabel,
            selected: widget.selected == allId,
            onTap: () => widget.onSelect(allId),
          ),
        ),
        footer: Tooltip(
          message: 'Gestisci i filtri',
          child: Pill(
            '',
            icon: Ic.tune,
            onTap: () => openHomeFilters(context),
          ),
        ),
        // Mientras se arrastra, la pastilla flota un poco más grande.
        proxyDecorator: (child, index, animation) => AnimatedBuilder(
          animation: animation,
          builder: (context, child) => Transform.scale(
            scale: 1 + 0.08 * Curves.easeOut.transform(animation.value),
            child: child,
          ),
          child: Material(color: Colors.transparent, child: child),
        ),
        onReorderStart: (i) {
          _from = i;
          HapticFeedback.selectionClick();
        },
        onReorderEnd: (i) {
          final from = _from;
          _from = null;
          // Soltada donde estaba: era una pulsación larga sobre una categoría.
          if (from == i && order[i].startsWith('cat:')) {
            showCategoryActions(context, order[i].substring(4));
          }
        },
        onReorderItem: (from, to) {
          if (to == from) return;
          final next = [...order];
          next.insert(to, next.removeAt(from));
          store.setFilterOrder(next);
        },
        itemCount: order.length,
        itemBuilder: (context, i) {
          final id = order[i];
          final cat = id.startsWith('cat:');
          return ReorderableDelayedDragStartListener(
            key: ValueKey(id),
            index: i,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Pill(
                labels[id]!,
                icon: !cat
                    ? null
                    : store.categoryLocked(id.substring(4))
                    ? Ic.lockOutline
                    : Ic.labelOutline,
                selected: widget.selected == id,
                onTap: () => widget.onSelect(id),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Arriba a la derecha: el espacio, la campanita y la lupa.
class _HeaderActions extends StatelessWidget {
  const _HeaderActions({required this.space});
  final ValueNotifier<String?> space;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _SpacePicker(space: space),
      const SizedBox(width: 8),
      const InboxButton(),
      const SizedBox(width: 8),
      Semantics(
        button: true,
        label: 'Cerca',
        excludeSemantics: true,
        child: Material(
          color: Colors.transparent,
          shape: CircleBorder(side: BorderSide(color: C.borderAccent)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => openSearch(context),
            child: SizedBox.square(
              dimension: 40,
              child: Ico(Ic.searchRounded, size: 20, color: C.text2),
            ),
          ),
        ),
      ),
    ],
  );
}

/// La búsqueda, en una hoja casi a pantalla completa por encima de lo que se
/// estaba viendo: al cerrarla, todo sigue donde estaba (pestaña y scroll).
Future<void> openSearch(BuildContext context, {String initial = ''}) {
  final query = ValueNotifier<String>(initial);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: C.bg,
    builder: (context) => FractionallySizedBox(
      heightFactor: 0.96,
      child: SearchPage(query: query),
    ),
  ).whenComplete(query.dispose);
}

class _SpacePicker extends StatelessWidget {
  const _SpacePicker({required this.space});
  final ValueNotifier<String?> space;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final id = space.value;
    final name = id == null ? 'Tutti' : store.spaceName(id);
    return Semantics(
      button: true,
      label: 'Spazio: $name',
      child: Material(
        color: id == null ? Colors.transparent : C.surface3,
        shape: StadiumBorder(
          side: BorderSide(color: id == null ? C.borderAccent : C.accent),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => _pick(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: SizedBox(
              height: 40,
              child: Padding(
                padding: const EdgeInsets.only(left: 12, right: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Ico(
                      Ic.hexagonOutlined,
                      size: 16,
                      color: id == null ? C.muted : C.accent,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Ico(Ic.expandMoreRounded, size: 20, color: C.muted),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pick(BuildContext context) async {
    final store = context.store;
    final counts = <String, int>{};
    for (final o in store.objects) {
      counts[o.space] = (counts[o.space] ?? 0) + 1;
    }
    Widget row(
      BuildContext sheet, {
      required String label,
      required int count,
      required bool on,
      required VoidCallback onTap,
      VoidCallback? onMore,
      String? shared,
    }) => ListTile(
      leading: Ico(
        on ? Ic.checkRounded : Ic.hexagonOutlined,
        size: 20,
        color: on ? C.accent : C.text2,
      ),
      title: Text(label, style: const TextStyle(fontSize: 15)),
      subtitle: shared == null
          ? null
          : Row(
              children: [
                Ico(Ic.share, size: 12, color: C.accent),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    shared,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: C.accent),
                  ),
                ),
              ],
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$count', style: TextStyle(fontSize: 13, color: C.muted)),
          if (onMore != null)
            IconButton(
              tooltip: 'Rinomina, duplica, elimina',
              icon: Ico(Ic.moreVert, size: 20, color: C.muted),
              onPressed: onMore,
            ),
        ],
      ),
      onTap: onTap,
    );

    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * 0.75,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Eyebrow('Spazi'),
              ),
              row(
                sheet,
                label: 'Tutti gli spazi',
                count: store.objects.length,
                on: space.value == null,
                onTap: () => Navigator.pop(sheet, ''),
              ),
              for (final sp in store.spaces)
                row(
                  sheet,
                  label: sp['name'] as String? ?? '',
                  count: counts[sp.id] ?? 0,
                  on: space.value == sp.id,
                  onTap: () => Navigator.pop(sheet, sp.id),
                  onMore: () => Navigator.pop(sheet, 'menu:${sp.id}'),
                  shared: spaceShareLabel(context, sp.id),
                ),
              ListTile(
                leading: Ico(Ic.add, size: 20, color: C.text2),
                title: const Text(
                  'Nuovo spazio…',
                  style: TextStyle(fontSize: 15),
                ),
                onTap: () => Navigator.pop(sheet, '+'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == '+') {
      final id = await createSpace(context);
      if (id != null) space.value = id;
    } else if (choice.startsWith('menu:')) {
      await spaceActions(context, choice.substring(5), space);
    } else {
      space.value = choice.isEmpty ? null : choice;
    }
  }
}

/// Rinomina, duplica o elimina un espacio. [current] es el espacio que se está
/// viendo: si se elimina, se vuelve a «Tutti»; si se duplica, se pasa a la copia.
Future<void> spaceActions(
  BuildContext context,
  String sid,
  ValueNotifier<String?> current,
) async {
  final store = context.store;
  final name = store.spaceName(sid);
  final isDefault = sid == defaultSpaceId;
  final action = await showModalBottomSheet<String>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Eyebrow(name),
          ),
          ListTile(
            leading: Ico(Ic.editOutlined, size: 20, color: C.text2),
            title: const Text('Rinomina', style: TextStyle(fontSize: 15)),
            onTap: () => Navigator.pop(sheet, 'rename'),
          ),
          if (AppState.isHub && !isDefault)
            ListTile(
              leading: Ico(Ic.share, size: 20, color: C.text2),
              title: Text(
                spaceShareLabel(sheet, sid) == null
                    ? 'Condividi lo spazio'
                    : 'Condivisione dello spazio',
                style: const TextStyle(fontSize: 15),
              ),
              subtitle: Text(
                spaceShareLabel(sheet, sid) ??
                    'Tutte le sue note, anche quelle nuove, con chi scegli',
                style: TextStyle(fontSize: 12, color: C.muted),
              ),
              onTap: () => Navigator.pop(sheet, 'share'),
            ),
          ListTile(
            leading: Ico(Ic.copyOutlined, size: 20, color: C.text2),
            title: const Text(
              'Duplica con le sue note',
              style: TextStyle(fontSize: 15),
            ),
            onTap: () => Navigator.pop(sheet, 'duplicate'),
          ),
          ListTile(
            enabled: !isDefault,
            leading: Ico(
              Ic.deleteOutline,
              size: 20,
              color: isDefault ? C.muted : C.danger,
            ),
            title: Text(
              'Elimina',
              style: TextStyle(
                fontSize: 15,
                color: isDefault ? C.muted : C.danger,
              ),
            ),
            subtitle: isDefault
                ? Text(
                    'È lo spazio principale: si può solo rinominare.',
                    style: TextStyle(fontSize: 12, color: C.muted),
                  )
                : null,
            onTap: () => Navigator.pop(sheet, 'delete'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case 'rename':
      final v = await askText(context, title: 'Rinomina spazio', initial: name);
      if (v != null && v.trim().isNotEmpty) store.put(sid, {'name': v.trim()});
    case 'duplicate':
      final id = newSpaceId();
      store.put(id, {'type': 'space', 'name': '$name (copia)'});
      final ids = [
        for (final o in store.objects)
          if (o.space == sid) o.id,
      ];
      if (ids.isNotEmpty) duplicateNotes(store, ids, intoSpace: id);
      current.value = id;
      _spaceSnack(
        context,
        ids.isEmpty
            ? 'Spazio duplicato'
            : 'Spazio duplicato con ${ids.length} note',
      );
    case 'share':
      await showSpaceShareSheet(context, sid);
    case 'delete':
      await _deleteSpace(context, sid, current);
  }
}

/// Eliminar un espacio: sus notas se mueven a otro o se eliminan con él. Se
/// puede deshacer.
Future<void> _deleteSpace(
  BuildContext context,
  String sid,
  ValueNotifier<String?> current,
) async {
  final store = context.store;
  final name = store.spaceName(sid);
  final notes = [
    for (final o in store.objects)
      if (o.space == sid) o.id,
  ];
  final others = [
    for (final sp in store.spaces)
      if (sp.id != sid) sp,
  ];
  final n = notes.length;
  // '' = eliminar también las notas; un id = moverlas a ese espacio.
  final to = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheet).height * 0.75,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: Text(
                'Eliminare «$name»?',
                style: const TextStyle(fontSize: 17),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(
                n == 0
                    ? 'Lo spazio è vuoto.'
                    : n == 1
                    ? 'Ha 1 nota. Dove va?'
                    : 'Ha $n note. Dove vanno?',
                style: TextStyle(fontSize: 14, color: C.text3),
              ),
            ),
            if (n > 0)
              for (final sp in others)
                ListTile(
                  leading: Ico(
                    Ic.driveFileMoveOutline,
                    size: 20,
                    color: C.text2,
                  ),
                  title: Text(
                    'Sposta in «${sp['name'] ?? ''}»',
                    style: const TextStyle(fontSize: 15),
                  ),
                  onTap: () => Navigator.pop(sheet, sp.id),
                ),
            ListTile(
              leading: Ico(Ic.deleteOutline, size: 20, color: C.danger),
              title: Text(
                n == 0 ? 'Elimina lo spazio' : 'Elimina anche le note',
                style: TextStyle(fontSize: 15, color: C.danger),
              ),
              onTap: () => Navigator.pop(sheet, ''),
            ),
          ],
        ),
      ),
    ),
  );
  if (to == null || !context.mounted) return;
  List<String> gone = const [];
  if (to.isEmpty) {
    gone = store.deleteObjs(notes);
  } else {
    for (final id in notes) {
      store.updateObj(id, {'space': to});
    }
  }
  store.delete(sid);
  if (current.value == sid) current.value = to.isEmpty ? null : to;
  _spaceSnack(
    context,
    to.isEmpty || n == 0
        ? 'Spazio eliminato'
        : 'Spazio eliminato, note spostate in «${store.spaceName(to)}»',
    undo: () {
      store.restore([sid, ...gone]);
      if (to.isNotEmpty) {
        for (final id in notes) {
          store.updateObj(id, {'space': sid});
        }
      }
    },
  );
}

void _spaceSnack(BuildContext context, String text, {VoidCallback? undo}) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          persist: false,
          duration: const Duration(seconds: 5),
          action: undo == null
              ? null
              : SnackBarAction(
                  label: 'Annulla',
                  textColor: C.accent,
                  onPressed: undo,
                ),
        ),
      );

String newSpaceId() =>
    'space-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

Future<String?> askText(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  bool obscure = false,
  TextCapitalization capitalization = TextCapitalization.sentences,
}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        title,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
      content: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: C.bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: C.border),
        ),
        child: TextField(
          controller: ctrl,
          autofocus: true,
          obscureText: obscure,
          textCapitalization: obscure
              ? TextCapitalization.none
              : capitalization,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (v) => Navigator.pop(context, v.trim()),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Annulla', style: TextStyle(color: C.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, ctrl.text.trim()),
          child: Text('OK', style: TextStyle(color: C.text)),
        ),
      ],
    ),
  );
}

/// El logo horizontal en la cabecera de inicio. El SVG trae un margen a la
/// izquierda del símbolo: se compensa para que el trazo empiece justo en el
/// borde del contenido, alineado con las tarjetas.
class HomeLogo extends StatelessWidget {
  const HomeLogo({super.key});

  static const height = 24.0;
  static const _ratio = 433.40 / 88.51; // viewBox del SVG
  // Margen izquierdo hasta donde se ve el trazo (la punta redondeada sobresale
  // medio grosor del inicio del trazo), en altos.
  static const _inset = (10.43 - 10.161 / 2 * 0.87286) / 88.51;

  @override
  Widget build(BuildContext context) => Transform.translate(
    offset: const Offset(-height * _inset, 0),
    child: SvgPicture.asset(
      'assets/brand/precord_orizzontale_scuro.svg',
      key: const ValueKey('home-logo'),
      height: height,
      width: height * _ratio,
      semanticsLabel: 'Pirecord',
    ),
  );
}

/// Muestra los avisos uno tras otro (si llegan dos a la vez, no se pisan).
class _AlertQueue {
  _AlertQueue(this._show);
  final Future<void> Function(Obj) _show;
  final _pending = <Obj>[];
  bool _running = false;

  void add(Obj o) {
    _pending.add(o);
    if (!_running) unawaited(_run());
  }

  Future<void> _run() async {
    _running = true;
    while (_pending.isNotEmpty) {
      await _show(_pending.removeAt(0));
    }
    _running = false;
  }
}
