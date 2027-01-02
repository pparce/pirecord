import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app_state.dart';
import '../data/vault.dart';
import '../security/device_auth.dart';
import '../sync/pairing.dart';
import '../sync/server_link.dart';
import '../sync/sync_service.dart';
import 'ai_section.dart';
import 'gemini_section.dart';
import 'transcribe_ui.dart' show TranscribeSection;
import 'backup_section.dart';
import 'icons.dart';
import 'mcp_section.dart';
import 'phone_transfer_ui.dart';
import 'common.dart';
import 'lock_screens.dart';
import 'scope.dart';
import 'share_ui.dart';
import 'shell.dart';
import 'theme.dart';
import 'themes.dart';
import 'update_ui.dart';
import 'unlock_password.dart';

/// Huella corta de una clave pública, para comparar a ojo en las dos pantallas.
Future<String> keyFingerprint(String publicKeyB64) async {
  final h = await Sha256().hash(base64Decode(publicKeyB64));
  final hex = h.bytes
      .take(4)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join()
      .toUpperCase();
  return '${hex.substring(0, 4)} ${hex.substring(4)}';
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.embedded = false, this.onClose});

  /// Como pestaña de la barra (sin «atrás» y con el hueco de la barra al final),
  /// o como pantalla aparte.
  final bool embedded;

  /// En el panel de la derecha (pantalla ancha): cerrarlo, y expandirlo a la
  /// tarjeta centrada o volver.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final sync = context.sync;
    final content = Constrained(
      child: ListenableBuilder(
        listenable: sync,
        builder: (context, _) => ListView(
          padding: EdgeInsets.fromLTRB(
            20,
            28,
            20,
            embedded ? MediaQuery.paddingOf(context).bottom + 24 : 32,
          ),
          children: [
            if (embedded)
              const Text(
                'Impostazioni',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.5,
                ),
              )
            else
              Row(
                children: [
                  RoundButton(
                    icon: Ic.chevronLeft,
                    tooltip: onClose == null ? 'Indietro' : 'Chiudi',
                    onTap: onClose ?? () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      'Impostazioni',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: C.muted),
                    ),
                  ),
                  const SizedBox(width: 44),
                ],
              ),
            const SizedBox(height: 24),
            const Eyebrow('Questo dispositivo'),
            const SizedBox(height: 8),
            Panel(
              radius: 14,
              onTap: () async {
                final name = await askText(
                  context,
                  title: 'Nome del dispositivo',
                  initial: sync.identity.name,
                );
                if (name != null && name.isNotEmpty) await app.rename(name);
              },
              child: Row(
                children: [
                  Ico(
                    AppState.isHub
                        ? Ic.smartphone
                        : (kIsWeb ? Ic.public : Ic.laptop),
                    size: 20,
                    color: C.text2,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          sync.identity.name,
                          style: const TextStyle(fontSize: 15),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppState.isHub
                              ? 'Principale: gli altri dispositivi si sincronizzano con questo'
                              : 'Si sincronizza con il telefono principale',
                          style: TextStyle(fontSize: 12, color: C.muted),
                        ),
                      ],
                    ),
                  ),
                  Ico(Ic.editOutlined, size: 16, color: C.faint),
                ],
              ),
            ),
            const SizedBox(height: 28),
            // Por temas, cada uno en su página: aquí solo la lista.
            for (final g in settingsGroups(context)) ...[
              _GroupTile(group: g),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
    return embedded ? content : Scaffold(body: SafeArea(child: content));
  }
}

/// Un tema de Impostazioni: su fila en la portada y su página.
class SettingsGroup {
  const SettingsGroup({
    required this.title,
    required this.icon,
    required this.subtitle,
    required this.sections,
  });
  final String title;
  final IconGlyph icon;
  final String subtitle;

  /// Las secciones de la página, con su título (o sin él, si ya lo trae).
  final List<(String?, Widget)> sections;
}

/// Los temas de Impostazioni, en orden; los que no tocan en este dispositivo
/// (o no tienen nada) no salen.
List<SettingsGroup> settingsGroups(BuildContext context) {
  final app = context.app;
  final sync = context.sync;
  final hub = AppState.isHub;
  final n = sync.peers.length;
  final online = sync.peers.where((p) => sync.isOnline(p.id)).length;
  return [
    SettingsGroup(
      title: 'Aspetto',
      icon: Ic.palette,
      subtitle: 'Tema: ${C.palette.name}',
      sections: [(null, const ThemeSection())],
    ),
    SettingsGroup(
      title: 'Dispositivi e sincronizzazione',
      icon: Ic.link,
      subtitle: hub
          ? (n == 0
                ? 'Collega un computer o il browser · Internet'
                : '${n == 1 ? '1 collegato' : '$n collegati'}'
                      '${online > 0 ? ', $online connessi' : ''} · Internet')
          : 'Telefono principale · Internet',
      sections: [
        (null, hub ? const _HubSection() : const _SatelliteSection()),
        ('Internet', const _RelaySection()),
        if (hub) ('Telefono nuovo', const PhoneTransferSection()),
      ],
    ),
    if (hub)
      const SettingsGroup(
        title: 'Condivisione',
        icon: Ic.share,
        subtitle: 'Persone con cui condividi note, inviti',
        sections: [('Persone', PeopleSection())],
      ),
    SettingsGroup(
      title: 'Intelligenza',
      icon: Ic.sparkles,
      subtitle: [
        'Gemini',
        'IA locale',
        if (app.transcriber.supported) 'trascrizione audio',
        if (app.mcp.available) 'Claude (MCP)',
      ].join(' · '),
      sections: [
        ('Gemini (in linea)', const GeminiSection()),
        ('Intelligenza locale', const AiSection()),
        if (app.transcriber.supported)
          ('Trascrizione', const TranscribeSection()),
        if (app.mcp.available) ('Claude (MCP)', const McpSection()),
      ],
    ),
    const SettingsGroup(
      title: 'Dati e backup',
      icon: Ic.database,
      subtitle: 'Esporta, importa, copie di sicurezza',
      sections: [('Dati', DataSection()), (null, BackupSection())],
    ),
    const SettingsGroup(
      title: 'Sicurezza',
      icon: Ic.lockOutline,
      subtitle: 'Blocco, password, sblocco con impronta',
      sections: [(null, _SecuritySection())],
    ),
    if (app.updates.available || app.releases.available)
      const SettingsGroup(
        title: 'Aggiornamenti',
        icon: Ic.update,
        subtitle: 'Versione e aggiornamenti dell\'app',
        sections: [(null, UpdateSection())],
      ),
  ];
}

class _GroupTile extends StatelessWidget {
  const _GroupTile({required this.group});
  final SettingsGroup group;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: group.title,
    excludeSemantics: true,
    child: Panel(
      radius: 16,
      padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => SettingsGroupScreen(group.title)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: C.surface3,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Ico(group.icon, size: 20, color: C.accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group.title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  group.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: C.muted),
                ),
              ],
            ),
          ),
          Ico(Ic.chevronRight, size: 18, color: C.faint),
        ],
      ),
    ),
  );
}

/// La página de un tema de Impostazioni (por su título: así se rehace con lo
/// que cambie mientras está abierta).
class SettingsGroupScreen extends StatelessWidget {
  const SettingsGroupScreen(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Constrained(
        child: ListenableBuilder(
          listenable: context.sync,
          builder: (context, _) {
            final g = settingsGroups(context)
                .where((g) => g.title == title)
                .firstOrNull;
            return ListView(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.paddingOf(context).bottom + 32,
              ),
              children: [
                Row(
                  children: [
                    RoundButton(
                      icon: Ic.chevronLeft,
                      tooltip: 'Indietro',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final (i, (name, section))
                    in (g?.sections ?? const <(String?, Widget)>[])
                        .indexed) ...[
                  SizedBox(height: i == 0 ? 16 : 32),
                  if (name != null) ...[
                    Eyebrow(name),
                    const SizedBox(height: 8),
                  ],
                  section,
                ],
              ],
            );
          },
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------- móvil

class _HubSection extends StatelessWidget {
  const _HubSection();

  @override
  Widget build(BuildContext context) {
    final sync = context.sync;
    final peers = sync.peers;
    final web = sync.myAddresses.isEmpty
        ? null
        : 'http://${sync.myAddresses.first}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Eyebrow('Dispositivi collegati'),
        const SizedBox(height: 8),
        if (peers.isEmpty)
          Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Nessuno. Le note restano solo su questo telefono finché non colleghi un computer '
              'o un browser.',
              style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
            ),
          ),
        for (final p in peers) _PeerTile(peer: p, online: sync.isOnline(p.id)),
        const SizedBox(height: 8),
        WideButton(
          'Collega un dispositivo',
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const ScanPairScreen())),
        ),
        const SizedBox(height: 12),
        if (sync.relay == null) ...[
          Text(
            'Per usare più dispositivi serve il tuo server di inoltro: prima ti chiederemo '
            'il codice della sua pagina /connetti, poi quello del dispositivo.',
            style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          web == null
              ? 'Sul computer apri l\'app desktop o la versione web, poi inquadra con il telefono il codice che compare.'
              : 'Sul computer apri l\'app desktop o la versione web (nella stessa rete Wi-Fi '
                    'anche $web), poi inquadra con il telefono il codice che compare.',
          style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
        ),
        if (web != null) ...[
          const SizedBox(height: 6),
          GestureDetector(
            onTap: () {
              Clipboard.setData(ClipboardData(text: web));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Indirizzo copiato')),
              );
            },
            child: Text(web, style: TextStyle(fontSize: 13, color: C.accent)),
          ),
        ],
      ],
    );
  }
}

class _PeerTile extends StatelessWidget {
  const _PeerTile({required this.peer, required this.online});
  final Peer peer;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final seen = peer.lastSeen == 0
        ? ''
        : 'visto ${formatDate(DateTime.fromMillisecondsSinceEpoch(peer.lastSeen))}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        radius: 14,
        child: Row(
          children: [
            Ico(
              switch (peer.platform) {
                'web' => Ic.public,
                'android' || 'ios' => Ic.smartphone,
                _ => Ic.laptop,
              },
              size: 20,
              color: C.text2,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(peer.name, style: const TextStyle(fontSize: 15)),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 3.5,
                        backgroundColor: online ? C.accent : C.faint,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        online
                            ? 'Connesso · cifrato'
                            : 'Non connesso${seen.isEmpty ? '' : ' · $seen'}',
                        style: TextStyle(fontSize: 12, color: C.muted),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () async {
                final hub = AppState.isHub;
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(
                      hub
                          ? 'Scollegare «${peer.name}»?'
                          : 'Scollegare dal telefono?',
                    ),
                    content: Text(
                      hub
                          ? 'Non potrà più sincronizzarsi. Le note che ha già restano su quel dispositivo.'
                          : 'Questo dispositivo smette di sincronizzarsi. Le note restano qui.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Annulla'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: Text(
                          'Scollega',
                          style: TextStyle(color: C.danger),
                        ),
                      ),
                    ],
                  ),
                );
                if (ok != true || !context.mounted) return;
                if (!await DeviceAuth.confirm('Scollega «${peer.name}»')) {
                  return;
                }
                if (context.mounted) await context.sync.unlink(peer.id);
              },
              child: Text(
                'Scollega',
                style: TextStyle(color: C.muted, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Móvil: escanear el QR del dispositivo nuevo y aprobarlo, siempre con huella / PIN.
/// Qué ha pasado al enlazar y qué hacer.
String pairingProblemText(PairingProblem? p) => switch (p) {
  PairingProblem.lanBlocked =>
    'Il computer non risponde sulla rete Wi-Fi: di solito lo blocca il suo '
        'firewall. Sul computer, sotto il codice, tocca «Indirizzo del '
        'server», collega lo stesso server di questo telefono e inquadra il '
        'codice nuovo.',
  PairingProblem.otherServer =>
    'Il dispositivo usa un server diverso da quello di questo telefono. '
        'Collegali allo stesso e inquadra il codice nuovo.',
  PairingProblem.serverDown =>
    'Questo telefono non raggiunge il server di inoltro. Controlla la '
        'connessione e riprova.',
  PairingProblem.deviceOffline =>
    'L\'altro dispositivo non è connesso al server di inoltro. Controlla '
        'che abbia internet, riapri il codice e riprova.',
  PairingProblem.refused =>
    'Il dispositivo risponde ma non accetta questo codice. Chiudi il codice '
        'sul computer, riaprilo e inquadra quello nuovo.',
  null => 'Collegamento non riuscito. Riprova con il codice ancora aperto.',
};

class ScanPairScreen extends StatefulWidget {
  const ScanPairScreen({super.key});

  @override
  State<ScanPairScreen> createState() => _ScanPairScreenState();
}

class _ScanPairScreenState extends State<ScanPairScreen> {
  final _scanner = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handling = false;

  /// Aprobado, y esperando a que conteste el otro.
  bool _connecting = false;
  String? _status;

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handling) return;
    final raw = capture.barcodes
        .map((b) => b.rawValue)
        .whereType<String>()
        .firstOrNull;
    if (raw == null) return;
    // Primer paso sin servidor: el QR de la página /connetti. Conectado, se sigue
    // aquí mismo con el del dispositivo.
    final link = ServerLink.tryParse(raw);
    if (link != null) {
      _handling = true;
      await _scanner.stop();
      if (!mounted) return;
      final done = await connectServerLink(context, link);
      if (!mounted) return;
      if (done) setState(() => _status = null);
      _reset();
      return;
    }
    final offer = PairingOffer.tryParse(raw);
    if (offer == null) {
      setState(() => _status = 'Questo codice non è di Pirecord.');
      return;
    }
    // Varios dispositivos = un servidor: sin el nuestro ni el del otro, primero el server.
    if (context.sync.relay == null && offer.relay == null) {
      setState(
        () => _status = 'Prima collega il tuo server: inquadra il codice della sua pagina /connetti.',
      );
      return;
    }
    _handling = true;
    await _scanner.stop();
    if (!mounted) return;
    final fp = await keyFingerprint(offer.publicKey);
    if (!mounted) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isDismissible: false,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Eyebrow('Nuovo dispositivo'),
              const SizedBox(height: 10),
              Text(
                'Collegare «${offer.name}»?',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Potrà leggere e modificare tutte le tue note. Controlla che il codice qui sotto '
                'sia lo stesso che vedi sullo schermo del dispositivo.',
                style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
              ),
              const SizedBox(height: 14),
              Text(
                fp,
                style: const TextStyle(
                  fontSize: 22,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              WideButton(
                'Approva con impronta o PIN',
                onTap: () => Navigator.pop(context, true),
              ),
              const SizedBox(height: 8),
              WideButton(
                'Annulla',
                primary: false,
                onTap: () => Navigator.pop(context, false),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !mounted) {
      _reset();
      return;
    }

    // Siempre: sin autenticación en el teléfono no se aprueba nada.
    final authed = await DeviceAuth.authenticate(
      'Approva il collegamento di «${offer.name}»',
    );
    if (!mounted) return;
    if (!authed) {
      final supported = await DeviceAuth.available();
      if (!mounted) return;
      setState(() {
        _status = supported ? 'Approvazione annullata.' : 'Imposta un blocco schermo (impronta, volto o PIN) sul telefono per collegare dispositivi.';
      });
      _reset();
      return;
    }

    setState(() {
      _connecting = true;
      _status =
          'Collegamento con «${offer.name}»… Tieni il codice aperto: può '
          'volerci fino a un minuto.';
    });
    try {
      final peer = await context.sync.approve(offer);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('«${peer.name}» collegato. I dati viaggiano cifrati.'),
        ),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = pairingProblemText(e is PairingFailure ? e.problem : null);
      });
      _reset();
    }
  }

  void _reset() {
    _handling = false;
    if (mounted && _connecting) setState(() => _connecting = false);
    if (mounted) _scanner.start();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                RoundButton(
                  icon: Ic.close,
                  tooltip: 'Chiudi',
                  onTap: () => Navigator.of(context).pop(),
                ),
                Expanded(
                  child: Text(
                    'COLLEGA UN DISPOSITIVO',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: C.accent,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                const SizedBox(width: 44),
              ],
            ),
            const SizedBox(height: 24),
            ListenableBuilder(
              listenable: context.sync,
              builder: (context, _) {
                final noServer = context.sync.relay == null;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (noServer) ...[
                      Text(
                        'PASSO 1 DI 2',
                        style: TextStyle(
                          fontSize: 12,
                          color: C.muted,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      noServer
                          ? 'Collega il tuo server: inquadra il codice della pagina /connetti.'
                          : 'Inquadra il codice che compare sul computer o nel browser.',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                      ),
                    ),
                    if (noServer) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Per usare più dispositivi serve un server di inoltro (vede solo dati '
                        'cifrati). Apri https://il-tuo-server/connetti sul computer; poi qui '
                        'inquadrerai il codice del dispositivo.',
                        style: TextStyle(
                          fontSize: 13,
                          color: C.muted,
                          height: 1.45,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => askRelayUrl(context),
                          child: const Text('Scrivi l\'indirizzo a mano'),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: C.borderStrong),
                  ),
                  child: _connecting
                      ? const Center(child: CircularProgressIndicator())
                      : MobileScanner(
                          controller: _scanner,
                          onDetect: _onDetect,
                        ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _status ?? 'Dopo la scansione dovrai confermare con impronta, volto o PIN.',
              style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------- escritorio / web

class _SatelliteSection extends StatelessWidget {
  const _SatelliteSection();

  @override
  Widget build(BuildContext context) {
    final sync = context.sync;
    final hub = sync.hub;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Eyebrow('Telefono principale'),
        const SizedBox(height: 8),
        if (hub == null) ...[
          Text(
            'Non collegato: le note restano su questo dispositivo. Collegalo al telefono per '
            'sincronizzarle (sempre cifrate, senza passare da nessun server).',
            style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
          ),
          const SizedBox(height: 12),
          WideButton(
            'Collega al telefono',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ShowPairCodeScreen()),
            ),
          ),
        ] else ...[
          _PeerTile(peer: hub, online: sync.isOnline(hub.id)),
          if (!sync.isOnline(hub.id))
            Text(
              'Apri l\'app sul telefono: la sincronizzazione riparte da sola. Intanto le modifiche restano qui o, con il server di inoltro, lo aspettano cifrate.',
              style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
            ),
        ],
      ],
    );
  }
}

/// Escritorio / web: muestra el QR para que el móvil lo escanee y lo apruebe.
class ShowPairCodeScreen extends StatefulWidget {
  const ShowPairCodeScreen({super.key});

  @override
  State<ShowPairCodeScreen> createState() => _ShowPairCodeScreenState();
}

class _ShowPairCodeScreenState extends State<ShowPairCodeScreen> {
  PairingOffer? _offer;
  String? _fingerprint;
  final _addr = TextEditingController();
  SyncService? _sync;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    final sync = _sync = context.sync;
    final offer = await sync.startPairing();
    final fp = await keyFingerprint(offer.publicKey);
    if (!mounted) return;
    setState(() {
      _offer = offer;
      _fingerprint = fp;
    });
    try {
      final peer = await sync.pairingResult!;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Collegato a «${peer.name}». Sincronizzazione in corso.',
          ),
        ),
      );
      Navigator.of(context).pop();
    } catch (_) {}
  }

  @override
  void dispose() {
    if (_sync?.activeOffer != null) _sync!.cancelPairing();
    _addr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offer = _offer;
    final sync = context.sync;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      RoundButton(
                        icon: Ic.close,
                        tooltip: 'Chiudi',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Collega al telefono',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Sul telefono: Impostazioni › Collega un dispositivo. Inquadra questo codice e '
                    'approva con impronta, volto o PIN.',
                    style: TextStyle(
                      fontSize: 14,
                      color: C.muted,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: offer == null
                          ? const SizedBox(width: 240, height: 240)
                          : QrImageView(
                              data: offer.encode(),
                              size: 240,
                              backgroundColor: Colors.white,
                              errorCorrectionLevel: QrErrorCorrectLevel.M,
                            ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_fingerprint != null)
                    Center(
                      child: Text(
                        _fingerprint!,
                        style: const TextStyle(
                          fontSize: 22,
                          letterSpacing: 2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Center(
                    child: Text(
                      'Lo stesso codice deve comparire sul telefono.',
                      style: TextStyle(fontSize: 12, color: C.muted),
                    ),
                  ),
                  if (sync.relay == null) ...[
                    const SizedBox(height: 28),
                    const Eyebrow('Il telefono è in un\'altra rete?'),
                    const SizedBox(height: 8),
                    Text(
                      'Collega questo dispositivo allo stesso server del telefono: il codice '
                      'si aggiorna e il telefono lo trova anche fuori casa.',
                      style: TextStyle(
                        fontSize: 13,
                        color: C.muted,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 10),
                    WideButton(
                      'Indirizzo del server',
                      primary: false,
                      onTap: () async {
                        if (!await askRelayUrl(context) || !mounted) return;
                        _sync?.cancelPairing();
                        setState(() {
                          _offer = null;
                          _fingerprint = null;
                        });
                        await _start();
                      },
                    ),
                  ],
                  const SizedBox(height: 28),
                  const Eyebrow('Il telefono non trova questo dispositivo?'),
                  const SizedBox(height: 8),
                  if (sync.relay == null &&
                      !kIsWeb &&
                      defaultTargetPlatform == TargetPlatform.linux) ...[
                    Text(
                      'Su Linux spesso è il firewall: collega il server qui sopra '
                      'oppure apri le porte 47820-47825 (TCP).',
                      style: TextStyle(
                        fontSize: 13,
                        color: C.muted,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    'Scrivi l\'indirizzo che il telefono mostra in Impostazioni (es. 192.168.1.20:47820) '
                    'e tieni questo codice aperto mentre lo scansioni.',
                    style: TextStyle(
                      fontSize: 13,
                      color: C.muted,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.centerLeft,
                          decoration: BoxDecoration(
                            color: C.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: C.border),
                          ),
                          child: TextField(
                            controller: _addr,
                            decoration: const InputDecoration(
                              hintText: '192.168.1.20:47820',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 110,
                        child: WideButton(
                          'Connetti',
                          primary: false,
                          onTap: () {
                            var a = _addr.text.trim().replaceFirst(
                              RegExp(r'^https?://'),
                              '',
                            );
                            a = a.replaceAll(RegExp(r'/.*$'), '');
                            if (a.isEmpty) return;
                            if (!a.contains(':')) a = '$a:47820';
                            sync.dialHub(a);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('In attesa del telefono su $a…'),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  if (sync.lastError != null) ...[
                    const SizedBox(height: 8),
                    ListenableBuilder(
                      listenable: sync,
                      builder: (context, _) => Text(
                        sync.lastError ?? '',
                        style: TextStyle(fontSize: 12, color: C.danger),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------- internet

/// El servidor de reenvío: con él, los dispositivos se encuentran también fuera de casa.
class _RelaySection extends StatelessWidget {
  const _RelaySection();

  @override
  Widget build(BuildContext context) {
    final sync = context.sync;
    final relay = sync.relay;
    final body = relay == null
        ? Text(
            'Solo rete locale. Con un server di inoltro i dispositivi si sincronizzano anche '
            'da reti diverse; il server vede solo dati cifrati e conserva quelli per chi è '
            'spento finché non si riconnette.',
            style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
          )
        : ListenableBuilder(
            listenable: relay,
            builder: (context, _) => Row(
              children: [
                CircleAvatar(
                  radius: 3.5,
                  backgroundColor: relay.connected ? C.accent : C.faint,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    relay.connected
                        ? 'Connesso a ${Uri.tryParse(relay.url)?.host ?? relay.url} · vede solo dati cifrati'
                        : (relay.lastError ?? 'Connessione in corso…'),
                    style: TextStyle(fontSize: 13, color: C.muted),
                  ),
                ),
              ],
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        body,
        const RelayAccess(),
        const SizedBox(height: 12),
        if (AppState.isHub) ...[
          WideButton(
            'Scansiona il QR del server',
            primary: relay == null,
            onTap: () async {
              final link = await Navigator.of(context).push<ServerLink>(
                MaterialPageRoute(builder: (_) => const _ScanServerScreen()),
              );
              if (link != null && context.mounted) {
                await connectServerLink(context, link);
              }
            },
          ),
          const SizedBox(height: 8),
        ],
        WideButton(
          relay == null ? 'Scrivi l\'indirizzo del server' : 'Cambia server',
          primary: false,
          onTap: () => askRelayUrl(context),
        ),
        if (relay != null) ...[
          const SizedBox(height: 8),
          WideButton(
            'Scollega il server',
            primary: false,
            onTap: () async {
              if (!await DeviceAuth.confirm('Scollega il server di inoltro')) {
                return;
              }
              if (context.mounted) await context.app.setRelayUrl('');
            },
          ),
        ],
      ],
    );
  }
}

/// Pide la dirección del servidor a mano (`note.dominio.it`, `https://…` o
/// `wss://…/relay`) y la usa. `true` si quedó elegido. En el móvil, con huella / PIN.
Future<bool> askRelayUrl(BuildContext context) async {
  final current = context.sync.relay?.url;
  final text = await askText(
    context,
    title: 'Server di inoltro',
    initial: current ?? '',
    hint: 'https://note.tuodominio.it',
    capitalization: TextCapitalization.none,
  );
  if (text == null || text.trim().isEmpty || !context.mounted) return false;
  final url = normalizeRelayUrl(text);
  if (url == null) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Indirizzo non valido.')));
    return false;
  }
  if (!await DeviceAuth.confirm('Usa il server ${Uri.parse(url).host}')) {
    return false;
  }
  if (!context.mounted) return false;
  await context.app.setRelayUrl(url);
  return true;
}

/// Conecta este teléfono al servidor del QR de `https://dominio/connetti` y, si el QR
/// lleva el código de administrador, lo reclama. Siempre con huella / PIN. `true` si
/// el servidor quedó elegido.
Future<bool> connectServerLink(BuildContext context, ServerLink link) async {
  final app = context.app;
  final sync = context.sync;
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));

  final ok = await showModalBottomSheet<bool>(
    context: context,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Eyebrow('Server di inoltro'),
            const SizedBox(height: 10),
            Text(
              'Usare «${link.host}»?',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              link.adminCode != null
                  ? 'I tuoi dispositivi si sincronizzeranno anche fuori casa tramite questo '
                        'server, che vede solo dati cifrati. Il codice contiene la chiave da '
                        'amministratore: questo telefono deciderà chi può usarlo.'
                  : 'I tuoi dispositivi si sincronizzeranno anche fuori casa tramite questo '
                        'server, che vede solo dati cifrati.',
              style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
            ),
            const SizedBox(height: 20),
            WideButton(
              'Usa questo server',
              onTap: () => Navigator.pop(context, true),
            ),
            const SizedBox(height: 8),
            WideButton(
              'Annulla',
              primary: false,
              onTap: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ),
    ),
  );
  if (ok != true) return false;
  if (!await DeviceAuth.confirm('Usa il server ${link.host}')) return false;

  if (sync.relay?.url != link.relayUrl) await app.setRelayUrl(link.relayUrl);
  final code = link.adminCode;
  if (code == null) {
    say('Server impostato: ${link.host}.');
    return true;
  }
  final owner = await sync.claimRelay(code);
  say(
    owner
        ? 'Collegato a ${link.host}: ora sei l\'amministratore.'
        : 'Collegato a ${link.host}, ma il codice amministratore non è stato accettato.',
  );
  return true;
}

/// Lee el QR de la página `/connetti` del servidor.
class _ScanServerScreen extends StatefulWidget {
  const _ScanServerScreen();

  @override
  State<_ScanServerScreen> createState() => _ScanServerScreenState();
}

class _ScanServerScreenState extends State<_ScanServerScreen> {
  final _scanner = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _done = false;
  String? _status;

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final v = b.rawValue;
      if (v == null) continue;
      final link = ServerLink.tryParse(v);
      if (link != null) {
        _done = true;
        Navigator.of(context).pop(link);
        return;
      }
    }
    if (_status == null) {
      setState(
        () => _status = 'Questo non è il codice di un server di Pirecord.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                RoundButton(
                  icon: Ic.close,
                  tooltip: 'Chiudi',
                  onTap: () => Navigator.of(context).pop(),
                ),
                Expanded(
                  child: Text(
                    'SERVER DI INOLTRO',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: C.accent,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                const SizedBox(width: 44),
              ],
            ),
            const SizedBox(height: 24),
            const Text(
              'Inquadra il codice della pagina /connetti del tuo server.',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w500,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 20),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: C.borderStrong),
                  ),
                  child: MobileScanner(
                    controller: _scanner,
                    onDetect: _onDetect,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _status ?? 'Aprila nel browser del computer, per esempio https://note.tuodominio.it/connetti.',
              style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------- seguridad

class _SecuritySection extends StatelessWidget {
  const _SecuritySection();

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final vault = app.store?.vault;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Le note sono cifrate su questo dispositivo. Tra dispositivi viaggiano solo cifrate '
          'end-to-end (X25519 + ChaCha20-Poly1305), direttamente in rete locale, senza server.',
          style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
        ),
        const SizedBox(height: 12),
        if (vault?.mode == VaultMode.password) ...[
          WideButton(
            'Cambia password',
            primary: false,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const _ChangePasswordScreen()),
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (AppState.isHub || vault?.mode == VaultMode.device) ...[
          if (!AppState.isHub) const _UnlockPasswordButton(),
          const _AuthIntervalPicker(),
          const SizedBox(height: 12),
        ],
        WideButton(
          'Blocca ora',
          primary: false,
          onTap: () {
            Navigator.of(context).popUntil((r) => r.isFirst);
            app.lock();
          },
        ),
        if (AppState.isHub)
          FutureBuilder<bool>(
            future: DeviceAuth.available(),
            builder: (context, snap) => snap.data == false
                ? Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      'Il telefono non ha un blocco schermo: l\'app si apre senza impronta e non '
                      'potrai collegare altri dispositivi finché non lo imposti.',
                      style: TextStyle(
                        fontSize: 13,
                        color: C.danger,
                        height: 1.45,
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
      ],
    );
  }
}

/// En un ordenador sin huella (Linux): crear o cambiar la contraseña de desbloqueo.
class _UnlockPasswordButton extends StatefulWidget {
  const _UnlockPasswordButton();

  @override
  State<_UnlockPasswordButton> createState() => _UnlockPasswordButtonState();
}

class _UnlockPasswordButtonState extends State<_UnlockPasswordButton> {
  bool _needed = false;
  bool _has = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final needed = await DeviceAuth.needsPassword();
    final has = await DeviceAuth.hasPassword();
    if (!mounted) return;
    setState(() {
      _needed = needed;
      _has = has;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_needed) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_has)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Questo computer non ha impronta: senza una password, chiunque lo '
              'usi può aprire l\'app.',
              style: TextStyle(fontSize: 13, color: C.danger, height: 1.45),
            ),
          ),
        WideButton(
          _has ? 'Cambia la password di sblocco' : 'Crea una password di sblocco',
          primary: !_has,
          onTap: () async {
            if (await UnlockPassword.create(context)) await _load();
          },
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _ChangePasswordScreen extends StatefulWidget {
  const _ChangePasswordScreen();

  @override
  State<_ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<_ChangePasswordScreen> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_a.text.length < 8) {
      return setState(() => _error = 'Almeno 8 caratteri.');
    }
    if (_a.text != _b.text) {
      return setState(() => _error = 'Le due password non coincidono.');
    }
    setState(() => _busy = true);
    final store = context.store;
    await store.flush();
    await store.vault!.changePassword(_a.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Password cambiata')));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Nuova password',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 24),
                PasswordField(
                  controller: _a,
                  hint: 'Nuova password',
                  autofocus: true,
                ),
                const SizedBox(height: 10),
                PasswordField(
                  controller: _b,
                  hint: 'Ripeti',
                  onSubmitted: (_) => _go(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: TextStyle(color: C.danger, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 20),
                WideButton(
                  _busy ? 'Un momento…' : 'Salva',
                  onTap: _busy ? null : _go,
                ),
                const SizedBox(height: 8),
                WideButton(
                  'Annulla',
                  primary: false,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Cada cuánto pedir la huella al abrir la app (en el móvil). Lo delicado del
/// enlace la pide siempre.
class _AuthIntervalPicker extends StatefulWidget {
  const _AuthIntervalPicker();

  @override
  State<_AuthIntervalPicker> createState() => _AuthIntervalPickerState();
}

class _AuthIntervalPickerState extends State<_AuthIntervalPicker> {
  Duration? _every;

  @override
  void initState() {
    super.initState();
    DeviceAuth.interval().then((d) {
      if (mounted) setState(() => _every = d);
    });
  }

  Future<void> _pick(Duration d) async {
    if (d == _every) return;
    // Cambiar cuánto protege la huella pide la huella.
    if (!await DeviceAuth.confirm('Cambia quando chiedere lo sblocco')) return;
    await DeviceAuth.setInterval(d);
    if (mounted) setState(() => _every = d);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Chiedi lo sblocco (impronta, Touch ID…) per aprire',
        style: TextStyle(fontSize: 14, color: C.text2),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final d in DeviceAuth.choices)
            Pill(
              DeviceAuth.label(d),
              selected: d == _every,
              onTap: _every == null ? null : () => _pick(d),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        'Collegare o scollegare un dispositivo e cambiare il server la chiedono sempre.',
        style: TextStyle(fontSize: 12, color: C.muted, height: 1.4),
      ),
    ],
  );
}
