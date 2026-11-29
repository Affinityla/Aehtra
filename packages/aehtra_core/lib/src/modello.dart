import 'dart:convert';
import 'package:http/http.dart' as http;
import 'archivio.dart';
import 'server.dart';

/// Un turno della conversazione.
class Turno {
  final bool io;
  final String testo;
  const Turno(this.io, this.testo);
}

/// Il modello di Aehtra (Qwen3-8B affinato) che gira sul pod RunPod.
///
/// Di norma l'app passa dal server AFFINITY (`/api/aehtra/chat`): il pod registra
/// da solo il proprio indirizzo quando si accende, quindi non c'è niente da incollare.
/// Un indirizzo manuale resta possibile per le prove.
class Modello {
  static const _kUrl = 'aehtra-url';
  static const _kChiave = 'aehtra-chiave';

  static const istruzioni =
      'Sei Aehtra, la IA di AFFINITY, un gioco di associazioni di parole. '
      'Ti ha creata Andrei. Rispondi in italiano, in modo breve e naturale, '
      'senza frasi fatte né saluti di rito.';

  final Archivio _archivio;
  final http.Client _http;
  final String serverBase;

  Modello(this._archivio, {http.Client? client, this.serverBase = Server.baseDefault})
      : _http = client ?? http.Client();

  /// Indirizzo manuale del pod (vuoto = collegamento automatico tramite il server).
  String get url => _archivio.leggi(_kUrl) ?? '';
  String get chiave => _archivio.leggi(_kChiave) ?? '';
  bool get manuale => url.isNotEmpty;

  /// Sempre vero: senza indirizzo manuale si usa il collegamento automatico.
  bool get configurato => true;

  Future<void> imposta({required String url, String chiave = ''}) async {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    if (u.endsWith('/v1')) u = u.substring(0, u.length - 3);
    if (u.isNotEmpty && !u.startsWith('http')) u = 'https://$u';
    await _archivio.scrivi(_kUrl, u);
    await _archivio.scrivi(_kChiave, chiave.trim());
  }

  Map<String, String> get _intestazioni => {
        'content-type': 'application/json',
        if (manuale && chiave.isNotEmpty) 'authorization': 'Bearer $chiave',
      };

  Uri get _chat => Uri.parse(manuale ? '$url/v1/chat/completions' : '$serverBase/api/aehtra/chat');

  /// Controlla se Aehtra è accesa e pronta. Lancia il motivo se non lo è.
  Future<String> prova() async {
    final r = await _http
        .get(Uri.parse(manuale ? '$url/salute' : '$serverBase/api/aehtra/salute'), headers: _intestazioni)
        .timeout(const Duration(seconds: 20));
    Map<String, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw 'Il server risponde con errore ${r.statusCode}.';
    }
    if (j['pronto'] == true) return manuale ? 'collegamento manuale' : 'collegamento automatico';
    if (j['acceso'] == false) throw 'Aehtra è spenta: accendi il pod su RunPod.';
    throw (j['errore'] as String?) ?? 'Aehtra si sta ancora caricando, riprova tra poco.';
  }

  /// Toglie il ragionamento interno di Qwen3 (<think>…</think>) dalla risposta.
  static String pulisci(String s) =>
      s.replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '').replaceAll(RegExp(r'^[\s\S]*</think>'), '').trim();

  /// Risponde all'ultima domanda tenendo conto della conversazione.
  Future<String> chiedi(List<Turno> storia) async {
    final r = await _http
        .post(_chat,
            headers: _intestazioni,
            body: jsonEncode({
              'model': 'aehtra',
              'messages': [
                {'role': 'system', 'content': istruzioni},
                for (final t in storia) {'role': t.io ? 'user' : 'assistant', 'content': t.testo},
              ],
              'temperature': 0.7,
              'max_tokens': 400,
            }))
        .timeout(const Duration(seconds: 60));
    Map<String, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw 'Il server risponde con errore ${r.statusCode}.';
    }
    if (r.statusCode != 200) throw (j['errore'] as String?) ?? 'Il server risponde con errore ${r.statusCode}.';
    final testo = pulisci(((j['choices'] as List).first as Map)['message']['content'] as String? ?? '');
    if (testo.isEmpty) throw 'Il modello ha dato una risposta vuota.';
    if (testo.startsWith('Il modello si sta ancora caricando')) throw testo;
    return testo;
  }
}
