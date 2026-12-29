import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../data/diary.dart';
import '../data/notes.dart';
import '../data/store.dart';
import 'audio.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'shell.dart' show openObject;
import 'theme.dart';
import 'transcribe_ui.dart' show autoTranscribe;
import 'voice_screen.dart';

/// La pestaña Diario: cómo fue hoy (umore, escribir, dictar o grabar), un
/// resumen de la semana o del mes y, debajo, los días en orden cronológico.
class DiaryPage extends StatefulWidget {
  const DiaryPage({super.key, required this.space});

  /// Espacio donde se crean las páginas nuevas (null: el de siempre).
  final ValueNotifier<String?> space;

  @override
  State<DiaryPage> createState() => _DiaryPageState();
}

/// Abre (o crea) la página de hoy del diario. Lo usa también el «+».
Future<void> openTodayDiary(BuildContext context, {String? space}) {
  final o = context.store.diaryFor(DateTime.now(), space: space);
  return openObject(context, o.id);
}

class _DiaryPageState extends State<DiaryPage> {
  /// 'week' o 'month'.
  String _period = 'week';

  /// Resúmenes de la IA ya hechos, por periodo («desde|hasta»).
  final _ai = <String, String>{};
  String? _thinking;

  (DateTime, DateTime) _range(DateTime today) => _period == 'week'
      ? (DateTime(today.year, today.month, today.day - 6), today)
      : (DateTime(today.year, today.month, today.day - 29), today);

  Future<void> _summarize(Store store, DateTime from, DateTime to) async {
    final key =
        '${formatLocal(from, time: false)}|${formatLocal(to, time: false)}';
    final digest = store.diaryDigest(from, to);
    if (digest.isEmpty) {
      _snack('Non hai ancora scritto niente in questo periodo.');
      return;
    }
    setState(() => _thinking = key);
    final text = await context.app.ai.summarizeDiary(digest);
    if (!mounted) return;
    setState(() {
      _thinking = null;
      if (text != null) _ai[key] = text;
    });
    if (text == null) _snack('Il modello locale non ha risposto.');
  }

  void _snack(String msg) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _dictate(Store store) async {
    final o = store.diaryFor(DateTime.now(), space: widget.space.value);
    await Navigator.of(context).push<VoiceResult>(
      MaterialPageRoute(builder: (_) => VoiceScreen(targetObject: o.id)),
    );
  }

  Future<void> _record(Store store) async {
    final data = await recordAudio(context);
    if (data == null || !mounted) return;
    final o = store.diaryFor(DateTime.now(), space: widget.space.value);
    final b = store.addBlock(o.id, BlockKind.audio, data: data);
    final t = context.app.transcriber;
    autoTranscribe(context, store, b.id);
    _snack(
      t.ready
          ? 'Audio aggiunto: lo sto trascrivendo'
          : t.supported
          ? 'Audio aggiunto. Aprilo e tocca «Trascrivi» per averlo in testo'
          : 'Audio aggiunto alla pagina di oggi',
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return ListenableBuilder(
      listenable: Listenable.merge([store, context.app.ai]),
      builder: (context, _) {
        final today = dayOf(DateTime.now());
        final entries = store.diaryEntries;
        final todayEntry = store.diaryOf(today);
        final streak = diaryStreak(store, today);
        final (from, to) = _range(today);
        final summary = diarySummary(store, from, to);
        final key =
            '${formatLocal(from, time: false)}|${formatLocal(to, time: false)}';
        final bottom = MediaQuery.paddingOf(context).bottom + 24;

        // Agrupadas por mes, de la más reciente a la más antigua.
        final groups = <String, List<Obj>>{};
        for (final o in entries) {
          final d = parseLocal(o.day) ?? today;
          (groups[monthTitle(d)] ??= []).add(o);
        }

        return ListView(
          padding: EdgeInsets.fromLTRB(16, 28, 16, bottom),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Diario',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
                if (streak > 0)
                  Tooltip(
                    message: 'Giorni di fila con una pagina',
                    child: Pill('$streak', icon: Ic.fire, height: 28),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            _TodayCard(
              store: store,
              entry: todayEntry,
              onMood: (m) {
                final o = store.diaryFor(today, space: widget.space.value);
                store.setMood(o.id, o.mood == m ? null : m);
              },
              onWrite: () => openTodayDiary(context, space: widget.space.value),
              onDictate: () => _dictate(store),
              onRecord: canRecordAudio ? () => _record(store) : null,
            ),
            const SizedBox(height: 14),
            _SummaryCard(
              summary: summary,
              period: _period,
              onPeriod: (p) => setState(() => _period = p),
              aiReady: context.app.ai.ready,
              aiText: _ai[key],
              thinking: _thinking == key,
              onSummarize: () => _summarize(store, from, to),
              onSave: (text) async {
                final o = store.createObj(
                  Kind.nota,
                  title:
                      'Diario · ${_period == 'week' ? 'settimana' : 'mese'} '
                      'al ${formatDate(to)}',
                  space: widget.space.value,
                );
                store.addBlock(o.id, BlockKind.text, data: {'text': text});
                await openObject(context, o.id);
              },
              onOpen: (o) => openObject(context, o.id),
            ),
            const SizedBox(height: 22),
            if (entries.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'Qui compariranno i tuoi giorni, dal più recente. '
                  'Comincia da oggi: scegli come ti senti o scrivi due righe.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: C.faint, height: 1.4),
                ),
              ),
            for (final MapEntry(key: month, value: list) in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
                child: Eyebrow(month),
              ),
              for (var i = 0; i < list.length; i++)
                _EntryTile(
                  store: store,
                  obj: list[i],
                  last: i == list.length - 1,
                  onTap: () => openObject(context, list[i].id),
                ),
              const SizedBox(height: 10),
            ],
          ],
        );
      },
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({
    required this.store,
    required this.entry,
    required this.onMood,
    required this.onWrite,
    required this.onDictate,
    required this.onRecord,
  });
  final Store store;
  final Obj? entry;
  final ValueChanged<int> onMood;
  final VoidCallback onWrite, onDictate;
  final VoidCallback? onRecord;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final text = e == null ? '' : store.diaryText(e);
    final audios = e == null
        ? 0
        : store.blocksOf(e.id).where((b) => b.kind == BlockKind.audio).length;
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Eyebrow(diaryTitle(DateTime.now())),
          const SizedBox(height: 6),
          const Text(
            'Com\'è andata la giornata?',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 14),
          MoodPicker(value: e?.mood, onPick: onMood),
          if (text.isNotEmpty || audios > 0) ...[
            const SizedBox(height: 14),
            GestureDetector(
              onTap: onWrite,
              child: Text(
                [
                  if (text.isNotEmpty) text,
                  if (audios > 0)
                    audios == 1 ? '🎙 1 audio' : '🎙 $audios audio',
                ].join('\n'),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: C.text3, height: 1.4),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Pill(
                text.isEmpty ? 'Scrivi' : 'Continua',
                icon: Ic.editOutlined,
                onTap: onWrite,
              ),
              Pill('Detta', icon: Ic.micNoneRounded, onTap: onDictate),
              if (onRecord != null)
                Pill('Audio', icon: Ic.voice, onTap: onRecord),
            ],
          ),
        ],
      ),
    );
  }
}

/// Las cinco caras del umore; la elegida, encendida.
class MoodPicker extends StatelessWidget {
  const MoodPicker({super.key, required this.value, required this.onPick});
  final int? value;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var m = 1; m <= 5; m++)
        Expanded(
          child: Semantics(
            button: true,
            selected: value == m,
            label: moodLabels[m - 1],
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onPick(m),
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 150),
                opacity: value == null || value == m ? 1 : 0.35,
                child: Column(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 46,
                      height: 46,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: value == m ? C.surface3 : Colors.transparent,
                        border: Border.all(
                          color: value == m ? C.accent : C.border,
                        ),
                      ),
                      child: Text(
                        moodFaces[m - 1],
                        style: const TextStyle(fontSize: 24),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      moodLabels[m - 1],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: value == m ? C.text : C.faint,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.summary,
    required this.period,
    required this.onPeriod,
    required this.aiReady,
    required this.aiText,
    required this.thinking,
    required this.onSummarize,
    required this.onSave,
    required this.onOpen,
  });
  final DiarySummary summary;
  final String period;
  final ValueChanged<String> onPeriod;
  final bool aiReady;
  final String? aiText;
  final bool thinking;
  final VoidCallback onSummarize;
  final ValueChanged<String> onSave;
  final ValueChanged<Obj> onOpen;

  @override
  Widget build(BuildContext context) {
    final avg = summary.averageMood;
    final extremes = summary.extremes;
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Eyebrow('Riepilogo')),
              Pill(
                '7 giorni',
                height: 26,
                fontSize: 12,
                selected: period == 'week',
                onTap: () => onPeriod('week'),
              ),
              const SizedBox(width: 6),
              Pill(
                '30 giorni',
                height: 26,
                fontSize: 12,
                selected: period == 'month',
                onTap: () => onPeriod('month'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _Stat(
                value: '${summary.written}/${summary.days}',
                label: 'giorni scritti',
              ),
              _Stat(
                value: avg == null
                    ? '—'
                    : '${moodFaces[avg.round() - 1]} ${avg.toStringAsFixed(1)}',
                label: 'umore medio',
              ),
            ],
          ),
          const SizedBox(height: 14),
          _MoodBars(timeline: summary.timeline),
          if (extremes != null) ...[
            const SizedBox(height: 12),
            _DayLink(
              label: 'Giorno migliore',
              obj: extremes.$1,
              onTap: () => onOpen(extremes.$1),
            ),
            _DayLink(
              label: 'Giorno più difficile',
              obj: extremes.$2,
              onTap: () => onOpen(extremes.$2),
            ),
          ],
          const SizedBox(height: 12),
          if (aiText != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: C.surface2,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Ico(Ic.sparkles, size: 14, color: C.accent),
                      SizedBox(width: 6),
                      Eyebrow('Riassunto · IA locale', color: C.accent),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    aiText!,
                    style: TextStyle(
                      fontSize: 14,
                      color: C.text2,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      Pill(
                        'Copia',
                        icon: Ic.copy,
                        height: 28,
                        fontSize: 12,
                        onTap: () => unawaited(
                          Clipboard.setData(ClipboardData(text: aiText!)),
                        ),
                      ),
                      Pill(
                        'Salva come nota',
                        icon: Ic.notes,
                        height: 28,
                        fontSize: 12,
                        onTap: () => onSave(aiText!),
                      ),
                      Pill(
                        'Rifai',
                        icon: Ic.autorenew,
                        height: 28,
                        fontSize: 12,
                        onTap: thinking ? null : onSummarize,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ] else if (aiReady)
            Align(
              alignment: Alignment.centerLeft,
              child: thinking
                  ? Row(
                      children: [
                        SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 1.6),
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Sto leggendo le tue pagine…',
                          style: TextStyle(fontSize: 13, color: C.muted),
                        ),
                      ],
                    )
                  : Pill(
                      'Riassumi con l\'IA',
                      icon: Ic.sparkles,
                      onTap: onSummarize,
                    ),
            )
          else
            Text(
              'Con l\'intelligenza locale attiva (Impostazioni) qui puoi '
              'avere anche un riassunto scritto dei tuoi giorni.',
              style: TextStyle(fontSize: 12, color: C.faint, height: 1.4),
            ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value, label;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 12, color: C.muted)),
      ],
    ),
  );
}

/// Una barra por día, tan alta como el umore; un punto si ese día no hay.
class _MoodBars extends StatelessWidget {
  const _MoodBars({required this.timeline});
  final List<(DateTime, int?)> timeline;

  @override
  Widget build(BuildContext context) {
    final short = timeline.length <= 7;
    return SizedBox(
      height: short ? 74 : 56,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (d, m) in timeline)
            Expanded(
              child: Tooltip(
                message:
                    '${formatDate(d)}${m == null ? '' : ' · ${moodLabels[m - 1]}'}',
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: short ? 6 : 1.5),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (m == null)
                        Container(
                          height: 4,
                          decoration: BoxDecoration(
                            color: C.border,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        )
                      else
                        Container(
                          height: (short ? 46 : 40) * m / 5,
                          decoration: BoxDecoration(
                            color: C.accent.withValues(alpha: 0.35 + 0.13 * m),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      if (short) ...[
                        const SizedBox(height: 6),
                        Text(
                          const ['L', 'M', 'M', 'G', 'V', 'S', 'D'][d.weekday -
                              1],
                          style: TextStyle(fontSize: 10.5, color: C.faint),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DayLink extends StatelessWidget {
  const _DayLink({required this.label, required this.obj, required this.onTap});
  final String label;
  final Obj obj;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 150,
            child: Text(label, style: TextStyle(fontSize: 13, color: C.muted)),
          ),
          Text(moodFaces[obj.mood! - 1], style: const TextStyle(fontSize: 14)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              obj.title.isEmpty ? (obj.day ?? '') : obj.title,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: C.accent),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Un día en la línea del tiempo: el número y el día de la semana a la
/// izquierda, unidos por una línea, y la página a la derecha.
class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.store,
    required this.obj,
    required this.last,
    required this.onTap,
  });
  final Store store;
  final Obj obj;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = parseLocal(obj.day);
    final text = store.diaryText(obj);
    final blocks = store.blocksOf(obj.id);
    final audios = blocks.where((b) => b.kind == BlockKind.audio).length;
    final images = blocks.where((b) => b.kind == BlockKind.image).length;
    final isToday = d != null && dayOf(d) == dayOf(DateTime.now());
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 44,
            child: Column(
              children: [
                Text(
                  d == null ? '?' : '${d.day}',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: isToday ? C.accent : C.text,
                  ),
                ),
                Text(
                  d == null
                      ? ''
                      : const [
                          'lun',
                          'mar',
                          'mer',
                          'gio',
                          'ven',
                          'sab',
                          'dom',
                        ][d.weekday - 1],
                  style: TextStyle(fontSize: 11, color: C.muted),
                ),
                if (!last)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: C.border,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                onTap: onTap,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (obj.mood case final m?) ...[
                          Text(
                            moodFaces[m - 1],
                            style: const TextStyle(fontSize: 16),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            obj.title.isEmpty ? 'Senza titolo' : obj.title,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (audios > 0) ...[
                          const SizedBox(width: 6),
                          Ico(Ic.voice, size: 14, color: C.muted),
                          if (audios > 1)
                            Text(
                              ' $audios',
                              style: TextStyle(fontSize: 12, color: C.muted),
                            ),
                        ],
                        if (images > 0) ...[
                          const SizedBox(width: 6),
                          Ico(Ic.imageOutlined, size: 14, color: C.muted),
                        ],
                      ],
                    ),
                    if (text.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        text,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: C.text3,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Las propiedades de una página del diario: el día y el umore.
class DiaryFields extends StatelessWidget {
  const DiaryFields({super.key, required this.store, required this.obj});
  final Store store;
  final Obj obj;

  @override
  Widget build(BuildContext context) {
    final d = parseLocal(obj.day);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              SizedBox(
                width: 84,
                child: Text(
                  'Giorno',
                  style: TextStyle(fontSize: 13, color: C.muted),
                ),
              ),
              GestureDetector(
                onTap: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: d ?? now,
                    firstDate: DateTime(now.year - 20),
                    lastDate: now,
                  );
                  if (picked == null) return;
                  final other = store.diaryOf(picked);
                  if (other != null && other.id != obj.id) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Quel giorno ha già la sua pagina'),
                      ),
                    );
                    return;
                  }
                  final wasDefault = d == null || obj.title == diaryTitle(d);
                  store.updateObj(obj.id, {
                    'day': formatLocal(picked, time: false),
                    if (wasDefault) 'title': diaryTitle(picked),
                  });
                },
                child: Text(
                  d == null ? 'Scegli' : diaryTitle(d),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('Umore', style: TextStyle(fontSize: 13, color: C.muted)),
        ),
        MoodPicker(
          value: obj.mood,
          onPick: (m) => store.setMood(obj.id, obj.mood == m ? null : m),
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}
