import 'package:flutter/material.dart';

import '../app_state.dart';
import '../updates/release_service.dart';
import '../updates/update_service.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'theme.dart';

/// Cierra la app para estrenar el parche, con las notas ya guardadas.
Future<void> _restart(AppState app) async {
  await app.store?.flush();
  await app.updates.restart();
}

/// El «sí» a la versión nueva: guarda las notas (la app se cierra al instalar), descarga
/// e instala.
Future<void> _install(AppState app) async {
  await app.store?.flush();
  await app.releases.install();
}

/// Qué se está haciendo con la versión nueva, en una frase.
String _releaseText(ReleaseService r) => switch (r.status) {
  ReleaseStatus.downloading => 'Scarico… ${(r.progress * 100).round()}%',
  ReleaseStatus.installing => 'Apro l\'installazione…',
  ReleaseStatus.installFailed =>
    'Non sono riuscito a installarla. Controlla la connessione e riprova.',
  _ => 'La scarico e la installo sopra questa. Le note restano dove sono.',
};

/// El aviso de «hay una versión nueva lista», arriba, por encima de todo: con la X para
/// seguir a lo tuyo y, en Android, Windows y macOS, el botón que reinicia la app.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final u = state.updates;
    final r = state.releases;
    return ListenableBuilder(
      listenable: Listenable.merge([u, r]),
      builder: (context, _) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, -0.4),
              end: Offset.zero,
            ).animate(a),
            child: child,
          ),
        ),
        child: !u.showBanner && !r.showBanner
            ? const SizedBox.shrink()
            : SafeArea(
                key: const ValueKey('update'),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      // La versión completa trae también lo del parche: va primero.
                      child: r.showBanner
                          ? _ReleaseCard(state: state)
                          : _Card(state: state),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// «Hay una versión nueva»: no se descarga nada hasta pulsar «Aggiorna».
class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final r = state.releases;
    return Material(
      color: C.surface2,
      elevation: 8,
      shadowColor: Colors.black,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: C.borderStrong),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        child: Row(
          children: [
            Ico(Ic.update, size: 20, color: C.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Nuova versione disponibile',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _releaseText(r),
                    style: TextStyle(
                      fontSize: 12,
                      color: C.muted,
                      height: 1.35,
                    ),
                  ),
                  if (r.status == ReleaseStatus.downloading) ...[
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: r.progress),
                  ],
                ],
              ),
            ),
            if (!r.busy) ...[
              TextButton(
                onPressed: () => _install(state),
                child: Text(
                  r.status == ReleaseStatus.installFailed
                      ? 'Riprova'
                      : 'Aggiorna',
                ),
              ),
              IconButton(
                tooltip: 'Non ora',
                onPressed: r.dismiss,
                icon: Ico(Ic.close, size: 18, color: C.muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final u = state.updates;
    final canApply = u.restarter.canRestart;
    return Material(
      color: C.surface2,
      elevation: 8,
      shadowColor: Colors.black,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: C.borderStrong),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        child: Row(
          children: [
            Ico(Ic.syncRounded, size: 20, color: C.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Aggiornamento pronto',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    !canApply
                        ? 'Si applica la prossima volta che apri l\'app.'
                        : u.relaunches
                        ? 'Riavvia per usare la versione nuova. Le note sono già salvate.'
                        : 'Chiudi l\'app per usare la versione nuova. Le note sono già salvate.',
                    style: TextStyle(
                      fontSize: 12,
                      color: C.muted,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            if (canApply)
              TextButton(
                onPressed: () => _restart(state),
                child: Text(u.relaunches ? 'Riavvia' : 'Chiudi e aggiorna'),
              ),
            IconButton(
              tooltip: 'Non ora',
              onPressed: u.dismiss,
              icon: Ico(Ic.close, size: 18, color: C.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ajustes › Aggiornamenti: qué versión corre, buscar a mano y, si hay una versión
/// completa nueva, instalarla. Los parches, solo en las builds que los reciben.
class UpdateSection extends StatelessWidget {
  const UpdateSection({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (app.releases.available) const _ReleaseSection(),
        if (app.releases.available && app.updates.available)
          const SizedBox(height: 20),
        if (app.updates.available) const _PatchSection(),
      ],
    );
  }
}

class _ReleaseSection extends StatelessWidget {
  const _ReleaseSection();

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final r = app.releases;
    return ListenableBuilder(
      listenable: r,
      builder: (context, _) {
        final found = r.release;
        final text = switch (r.status) {
          ReleaseStatus.checking => 'Cerco una nuova versione…',
          ReleaseStatus.checkFailed =>
            'Non sono riuscito a controllare. Riprovo più tardi.',
          _ when found != null => _releaseText(r),
          _ => 'È l\'ultima versione.',
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Panel(
              radius: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    found != null
                        ? 'Nuova versione: ${found.version} (${found.build})'
                        : r.build == null
                        ? 'Versione dell\'app'
                        : 'Versione installata: ${r.build}',
                    style: const TextStyle(fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(text, style: TextStyle(fontSize: 12, color: C.muted)),
                  if (r.status == ReleaseStatus.downloading) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(value: r.progress),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (found != null)
              WideButton(
                'Scarica e installa',
                onTap: r.busy ? null : () => _install(app),
              )
            else
              WideButton(
                'Cerca una nuova versione',
                primary: false,
                onTap: r.busy ? null : () => r.check(force: true),
              ),
          ],
        );
      },
    );
  }
}

class _PatchSection extends StatelessWidget {
  const _PatchSection();

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final u = app.updates;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final version = u.patch == null
            ? 'Versione di base'
            : 'Aggiornamento ${u.patch}';
        final (text, busy) = switch (u.status) {
          UpdateStatus.checking => ('Cerco aggiornamenti…', true),
          UpdateStatus.downloading => ('Scarico l\'aggiornamento…', true),
          UpdateStatus.ready => (
            'Aggiornamento scaricato: si applica al riavvio.',
            false,
          ),
          UpdateStatus.upToDate => ('È l\'ultima versione.', false),
          UpdateStatus.failed => (
            'Non sono riuscito a controllare. Riprovo più tardi.',
            false,
          ),
          UpdateStatus.unavailable => (
            'Questa installazione non riceve aggiornamenti.',
            false,
          ),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Panel(
              radius: 14,
              child: Row(
                children: [
                  Ico(Ic.syncRounded, size: 20, color: C.text2),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(version, style: const TextStyle(fontSize: 15)),
                        const SizedBox(height: 2),
                        Text(
                          text,
                          style: TextStyle(fontSize: 12, color: C.muted),
                        ),
                      ],
                    ),
                  ),
                  if (busy)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (u.status == UpdateStatus.ready && u.restarter.canRestart)
              WideButton(
                u.relaunches ? 'Riavvia ora' : 'Chiudi e aggiorna',
                onTap: () => _restart(app),
              )
            else
              WideButton(
                'Cerca aggiornamenti',
                primary: false,
                onTap: busy ? null : () => u.check(force: true),
              ),
            const SizedBox(height: 8),
            Text(
              'Le correzioni arrivano da sole, senza reinstallare: l\'app le scarica '
              'in background e le applica al riavvio.',
              style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
            ),
          ],
        );
      },
    );
  }
}
