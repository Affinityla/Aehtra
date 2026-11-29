import 'dart:convert';
import 'package:http/http.dart' as http;
import 'archivio.dart';

/// Un turno della conversazione.
class Turno {
  final bool io;
  final String testo;
  const Turno(this.io, this.testo);
}

/// Il modello di Aehtra (Qwen3-8B affinato), servito su un server suo
/// (RunPod con vLLM o Ollama) tramite l'interfaccia compatibile OpenAI:
/// GET /v1/models e POST /v1/chat/completions.
class Modello {
  static const _kUrl = 'aehtra-url';
  static const _kChiave = 'aehtra-chiave';

  static const istruzioni =
      'Sei Aehtra, la IA di AFFINITY, un gioco di associazioni di parole. '
      'Ti ha creata Andrei. Rispondi in italiano, in modo breve e naturale, '
      'senza frasi fatte né saluti di rito. /no_think';

  final Archivio _archivio;
  final http.Client _http;
  String? _id;

  Modello(this._archivio, {http.Client? client}) : _http = client ?? http.Client();

  /// Indirizzo del server, ad es. https://xxxx-8000.proxy.runpod.net
  String get url => _archivio.leggi(_kUrl) ?? '';
  String get chiave => _archivio.leggi(_kChiave) ?? '';
  bool get configurato => url.isNotEmpty;

  Future<void> imposta({required String url, String chiave = ''}) async {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    if (u.endsWith('/v1')) u = u.substring(0, u.length - 3);
    if (u.isNotEmpty && !u.startsWith('http')) u = 'https://$u';
    await _archivio.scrivi(_kUrl, u);
    await _archivio.scrivi(_kChiave, chiave.trim());
    _id = null;
  }

  Map<String, String> get _intestazioni => {
        'content-type': 'application/json',
        if (chiave.isNotEmpty) 'authorization': 'Bearer $chiave',
      };

  /// Chiede al server il nome del modello caricato. Lancia il motivo se non risponde.
  Future<String> prova() async {
    if (!configurato) throw 'Manca l\'indirizzo del server di Aehtra.';
    final r = await _http
        .get(Uri.parse('$url/v1/models'), headers: _intestazioni)
        .timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw 'Il server risponde con errore ${r.statusCode}.';
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final l = j['data'] as List? ?? const [];
    if (l.isEmpty) throw 'Il server è acceso ma non ha nessun modello caricato.';
    final ids = [for (final m in l) (m as Map)['id'] as String];
    // la versione riaddestrata con i feedback, se c'è, ha la precedenza
    return _id = ids.firstWhere((i) => i == 'aehtra-nuova',
        orElse: () => ids.firstWhere((i) => i == 'aehtra', orElse: () => ids.first));
  }

  /// Toglie il ragionamento interno di Qwen3 (<think>…</think>) dalla risposta.
  static String pulisci(String s) =>
      s.replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '').replaceAll(RegExp(r'^[\s\S]*</think>'), '').trim();

  /// Risponde all'ultima domanda tenendo conto della conversazione.
  Future<String> chiedi(List<Turno> storia) async {
    final id = _id ?? await prova();
    final r = await _http
        .post(Uri.parse('$url/v1/chat/completions'),
            headers: _intestazioni,
            body: jsonEncode({
              'model': id,
              'messages': [
                {'role': 'system', 'content': istruzioni},
                for (final t in storia) {'role': t.io ? 'user' : 'assistant', 'content': t.testo},
              ],
              'temperature': 0.7,
              'max_tokens': 600,
            }))
        .timeout(const Duration(seconds: 120));
    if (r.statusCode != 200) {
      _id = null;
      throw 'Il server risponde con errore ${r.statusCode}.';
    }
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final testo = pulisci(((j['choices'] as List).first as Map)['message']['content'] as String? ?? '');
    if (testo.isEmpty) throw 'Il modello ha dato una risposta vuota.';
    return testo;
  }
}
