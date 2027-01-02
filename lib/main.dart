import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'data/linux_data_dir.dart';
import 'ui/lock_screens.dart';
import 'ui/scope.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'ui/themes.dart';
import 'ui/unlock_password.dart';
import 'ui/update_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Antes de leer nada del disco: decide dónde están los datos.
  await prepareLinuxDataDir();
  // El tema elegido, antes de pintar nada.
  await AppTheme.load();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.black,
    ),
  );
  UnlockPassword.install();
  runApp(NoteApp(state: AppState()..boot()));
}

class NoteApp extends StatefulWidget {
  const NoteApp({super.key, required this.state});
  final AppState state;

  @override
  State<NoteApp> createState() => _NoteAppState();
}

class _NoteAppState extends State<NoteApp> {
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      // Al salir, a disco ya; al volver, la red puede ser otra.
      onHide: () => widget.state.store?.flush(),
      // onShow, no onResume: solo al volver de estar oculta. Diálogos como el de la
      // huella también pasan por «inactiva → activa» y no deben tocar la red.
      onShow: () => widget.state.sync?.resume(),
      // Escritorio: al cerrar, liberar el modelo de IA antes de salir.
      onExitRequested: () async {
        await widget.state.ai.shutdown();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: widget.state,
      child: MaterialApp(
        title: 'Pirecord',
        navigatorKey: UnlockPassword.navigator,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        // En pantalla ancha (escritorio, tableta) los avisos no ocupan todo el
        // ancho: van centrados abajo con un ancho fijo.
        builder: (context, child) {
          // Encima de todo: el aviso de que hay una versión nueva lista.
          final content = Stack(
            children: [
              child!,
              UpdateBanner(state: widget.state),
            ],
          );
          if (MediaQuery.sizeOf(context).width < 600) return content;
          final theme = Theme.of(context);
          return Theme(
            data: theme.copyWith(
              snackBarTheme: theme.snackBarTheme.copyWith(width: 420),
            ),
            child: content,
          );
        },
        home: ListenableBuilder(
          listenable: widget.state,
          builder: (context, _) => switch (widget.state.phase) {
            // Igual que la pantalla de inicio del sistema: el logo sobre negro,
            // para que no haya salto mientras se abren los datos.
            Phase.loading => const Scaffold(
              body: Center(
                child: Image(
                  image: AssetImage('assets/icon/splash.png'),
                  width: 192,
                  height: 192,
                ),
              ),
            ),
            Phase.setup => const SetupPasswordScreen(),
            Phase.locked => const UnlockScreen(),
            Phase.error => ErrorScreen(message: widget.state.error ?? ''),
            Phase.ready => const Shell(),
          },
        ),
      ),
    );
  }
}
