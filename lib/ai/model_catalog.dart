/// Un modelo que se puede descargar y usar para entender los comandos.
class AiModelOption {
  const AiModelOption({
    required this.id,
    required this.name,
    required this.url,
    required this.sha256,
    required this.megabytes,
    required this.note,
  });

  final String id;
  final String name;
  final String url;

  /// Para comprobar la descarga (`null`: sin comprobar).
  final String? sha256;
  final int megabytes;

  /// Qué tal va (para elegir): velocidad y precisión medidas.
  final String note;

  String get size => megabytes >= 1000
      ? '${(megabytes / 1000).toStringAsFixed(1).replaceAll('.', ',')} GB'
      : '$megabytes MB';

  String get label => '$name · $size';
}

const _hf = 'https://huggingface.co';

/// Los modelos que se pueden elegir en Impostazioni, todos GGUF cuantizados a 4 bits
/// (Q4_K_M) para llama.cpp. El primero es el de por defecto.
///
/// Medidos con tool/ai_eval (16 frases, solo CPU) el 2026-12-12. Descartados por
/// fallar mucho o ir más lentos que Qwen3 1.7B en CPU: Qwen3.5 0.8B (14/16 pero
/// 2× más lento: su arquitectura aún va mal en CPU), LFM2 350M (5/16), LFM2 700M
/// (10/16) y LFM2.5 1.2B (8/16), que se inventan contenido.
const aiModels = [
  AiModelOption(
    id: 'qwen3-1.7b',
    name: 'Qwen3 1.7B',
    url: '$_hf/unsloth/Qwen3-1.7B-GGUF/resolve/main/Qwen3-1.7B-Q4_K_M.gguf',
    sha256: 'b139949c5bd74937ad8ed8c8cf3d9ffb1e99c866c823204dc42c0d91fa181897',
    megabytes: 1107,
    note: 'Il più preciso: 26 frasi su 27. ≈4 s per frase su un telefono senza GPU.',
  ),
  AiModelOption(
    id: 'qwen3-0.6b',
    name: 'Qwen3 0.6B',
    url: '$_hf/unsloth/Qwen3-0.6B-GGUF/resolve/main/Qwen3-0.6B-Q4_K_M.gguf',
    sha256: 'ac2d97712095a558e31573f62f466a3f9d93990898b0ec79d7c974c1780d524a',
    megabytes: 397,
    note: 'Il più veloce: ≈2 s per frase. 23 frasi su 27: a volte scambia una chiamata per un appuntamento.',
  ),
  AiModelOption(
    id: 'gemma3-1b',
    name: 'Gemma 3 1B',
    url:
        '$_hf/unsloth/gemma-3-1b-it-GGUF/resolve/main/gemma-3-1b-it-Q4_K_M.gguf',
    sha256: '8270790f3ab69fdfe860b7b64008d9a19986d8df7e407bb018184caa08798ebd',
    megabytes: 806,
    note: 'Di Google. ≈3 s per frase, ma sbaglia spesso: 13 frasi su 24.',
  ),
];

AiModelOption aiModelById(String? id) =>
    aiModels.firstWhere((m) => m.id == id, orElse: () => aiModels.first);
