import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app_state.dart';
import '../security/device_auth.dart';
import '../sync/phone_transfer.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'theme.dart';

/// Ajustes del móvil: pasar todo a un teléfono nuevo (o recibirlo).
class PhoneTransferSection extends StatelessWidget {
  const PhoneTransferSection({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Cambi telefono? Passa note, dispositivi collegati e condivisioni al nuovo, '
        'nella stessa rete Wi-Fi. I computer collegati lo riconoscono da soli.',
        style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
      ),
      const SizedBox(height: 12),
      WideButton(
        'Questo è il telefono nuovo',
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const ReceivePhoneScreen())),
      ),
      const SizedBox(height: 8),
      WideButton(
        'Passa a un telefono nuovo',
        primary: false,
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const SendPhoneScreen())),
      ),
    ],
  );
}

class _Frame extends StatelessWidget {
  const _Frame({required this.title, required this.children});
  final String title;
  final List<Widget> children;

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
                    title.toUpperCase(),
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
            ...children,
          ],
        ),
      ),
    ),
  );
}

const _h = TextStyle(fontSize: 20, fontWeight: FontWeight.w500, height: 1.3);
final _p = TextStyle(fontSize: 13, color: C.muted, height: 1.45);

// ---------------------------------------------------------------- teléfono nuevo

class ReceivePhoneScreen extends StatefulWidget {
  const ReceivePhoneScreen({super.key});

  @override
  State<ReceivePhoneScreen> createState() => _ReceivePhoneScreenState();
}

class _ReceivePhoneScreenState extends State<ReceivePhoneScreen> {
  TransferReceiver? _receiver;
  String? _error;
  String? _working;
  int? _received;
  String _from = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    final app = context.app;
    try {
      final r = await TransferReceiver.start(name: AppState.defaultDeviceName);
      if (!mounted) {
        await r.close();
        return;
      }
      setState(() => _receiver = r);
      final pkg = await r.result;
      if (!mounted) return;
      setState(() => _working = 'Salvo le note…');
      try {
        await app.adoptPhone(pkg);
        await r.confirm();
        if (!mounted) return;
        setState(() {
          _working = null;
          _received = pkg.recs.length;
          _from = pkg.from;
        });
      } catch (e) {
        await r.confirm(error: '$e');
        rethrow;
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _working = null;
        _error = '$e';
      });
    } finally {
      await _receiver?.close();
    }
  }

  @override
  void dispose() {
    _receiver?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = _receiver;
    if (_received != null) {
      return _Frame(
        title: 'Telefono nuovo',
        children: [
          Ico(Ic.check, size: 40, color: C.accent),
          const SizedBox(height: 16),
          const Text('Fatto: ora il telefono principale è questo.', style: _h),
          const SizedBox(height: 10),
          Text(
            'Ricevuti $_received elementi${_from.isEmpty ? '' : ' da «$_from»'}. I computer e '
            'i browser collegati si sincronizzano con questo telefono senza rifare nulla. '
            'Riattiva qui il backup automatico (Impostazioni › Backup): la sua password non '
            'passa da un telefono all\'altro.',
            style: _p,
          ),
          const Spacer(),
          WideButton('Chiudi', onTap: () => Navigator.of(context).pop()),
        ],
      );
    }
    return _Frame(
      title: 'Telefono nuovo',
      children: [
        const Text(
          'Sul telefono vecchio: Impostazioni › Telefono nuovo › «Passa a un telefono nuovo», '
          'e inquadra questo codice.',
          style: _h,
        ),
        const SizedBox(height: 20),
        Center(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: r == null
                ? const SizedBox(width: 240, height: 240)
                : QrImageView(
                    data: r.offer.encode(),
                    size: 240,
                    backgroundColor: Colors.white,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                  ),
          ),
        ),
        const SizedBox(height: 16),
        if (_working != null)
          Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Text(_working!, style: _p),
            ],
          )
        else
          Text(
            _error ??
                (r != null && r.offer.addrs.isEmpty
                    ? 'Questo telefono non è connesso a una rete Wi-Fi: collegalo alla stessa '
                          'rete del telefono vecchio e riapri questa schermata.'
                    : 'Tieni aperta questa schermata, con i due telefoni nella stessa rete Wi-Fi. '
                          'Le note che hai già qui restano e si uniscono a quelle in arrivo.'),
            style: _p.copyWith(color: _error == null ? C.muted : C.danger),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- teléfono viejo

class SendPhoneScreen extends StatefulWidget {
  const SendPhoneScreen({super.key});

  @override
  State<SendPhoneScreen> createState() => _SendPhoneScreenState();
}

class _SendPhoneScreenState extends State<SendPhoneScreen> {
  final _scanner = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handling = false;
  String? _status;
  double? _progress;
  bool _done = false;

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
    final offer = TransferOffer.tryParse(raw);
    if (offer == null) {
      setState(
        () => _status =
            'Questo non è il codice del telefono nuovo. Sul nuovo: Impostazioni › '
            '«Questo è il telefono nuovo».',
      );
      return;
    }
    _handling = true;
    await _scanner.stop();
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
              const Eyebrow('Telefono nuovo'),
              const SizedBox(height: 10),
              const Text(
                'Passare tutto al telefono nuovo?',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                'Riceverà tutte le note e diventerà il telefono principale: i computer collegati e '
                'le persone con cui condividi passeranno a lui. Questo telefono tiene una copia '
                'delle note, ma senza più collegamenti.',
                style: _p,
              ),
              const SizedBox(height: 20),
              WideButton(
                'Conferma con impronta o PIN',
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
    if (ok != true || !mounted) return _reset();

    // Como al enlazar: sin autenticación en el teléfono no sale nada.
    final authed = await DeviceAuth.authenticate(
      'Passa tutto al telefono nuovo',
    );
    if (!mounted) return;
    if (!authed) {
      final supported = await DeviceAuth.available();
      if (!mounted) return;
      setState(() {
        _status = supported
            ? 'Annullato.'
            : 'Imposta un blocco schermo (impronta, volto o PIN) su questo telefono per '
                  'passare i dati.';
      });
      return _reset();
    }

    final app = context.app;
    setState(() {
      _status = null;
      _progress = 0;
    });
    try {
      await sendTransfer(
        offer,
        app.store!,
        name: app.sync!.identity.name,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      await app.handOverPhone();
      if (!mounted) return;
      setState(() => _done = true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _progress = null;
        _status = '$e';
      });
      _reset();
    }
  }

  void _reset() {
    _handling = false;
    if (mounted) _scanner.start();
  }

  Future<void> _wipe() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancellare questo telefono?'),
        content: const Text(
          'Le note sono già sul telefono nuovo. Qui si cancellano tutte, insieme alle impostazioni.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Cancella', style: TextStyle(color: C.danger)),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final app = context.app;
    Navigator.of(context).popUntil((r) => r.isFirst);
    await app.wipe();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) {
      return _Frame(
        title: 'Telefono nuovo',
        children: [
          Ico(Ic.check, size: 40, color: C.accent),
          const SizedBox(height: 16),
          const Text(
            'Fatto: il telefono principale ora è quello nuovo.',
            style: _h,
          ),
          const SizedBox(height: 10),
          Text(
            'Questo telefono tiene una copia delle note, scollegata da tutto. Se non ti serve '
            'più puoi cancellarla.',
            style: _p,
          ),
          const Spacer(),
          WideButton(
            'Cancella i dati da questo telefono',
            primary: false,
            onTap: _wipe,
          ),
          const SizedBox(height: 8),
          WideButton('Tienili', onTap: () => Navigator.of(context).pop()),
        ],
      );
    }
    final progress = _progress;
    return _Frame(
      title: 'Passa a un telefono nuovo',
      children: [
        const Text(
          'Sul telefono nuovo: Impostazioni › Telefono nuovo › «Questo è il telefono nuovo». '
          'Poi inquadra il codice che compare.',
          style: _h,
        ),
        const SizedBox(height: 20),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: C.borderStrong),
              ),
              child: progress != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            LinearProgressIndicator(
                              value: progress >= 1 ? null : progress,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              progress >= 1
                                  ? 'Il telefono nuovo sta salvando…'
                                  : 'Invio ${(progress * 100).round()}%',
                              style: _p,
                            ),
                          ],
                        ),
                      ),
                    )
                  : MobileScanner(controller: _scanner, onDetect: _onDetect),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          _status ??
              'I due telefoni devono essere nella stessa rete Wi-Fi. Dopo la scansione dovrai '
                  'confermare con impronta, volto o PIN.',
          style: _p,
        ),
      ],
    );
  }
}
