import 'dart:convert';
import 'package:http/http.dart' as http;

/// Parla con il server di AFFINITY (Maestro, lezioni, contenuti).
class Server {
  static const baseDefault = 'https://affinity.sascau1607.workers.dev';

  final String base;
  final http.Client _http;

  Server({this.base = baseDefault, http.Client? client}) : _http = client ?? http.Client();

  Uri uri(String percorso) => Uri.parse('$base$percorso');

  /// Scarica un indirizzo del server (usato anche dai contenuti).
  Future<http.Response> get(String percorso, {Duration attesa = const Duration(seconds: 30)}) =>
      _http.get(uri(percorso)).timeout(attesa);

  /// Chiede una risposta al Maestro. Lancia un'eccezione con il motivo se non risponde.
  Future<String> chiediMaestro(String q) async {
    final r = await _http
        .post(uri('/api/maestro'),
            headers: {'content-type': 'application/json'}, body: jsonEncode({'q': q}))
        .timeout(const Duration(seconds: 60));
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    if (j['a'] is String && (j['a'] as String).isNotEmpty) return j['a'] as String;
    if (j['off'] == true) throw 'Il Maestro non è ancora collegato.';
    if (j['limite'] == true) throw 'Oggi il Maestro è stanco, riprova domani.';
    throw 'Il Maestro non risponde. ${j['det'] ?? ''}';
  }

  /// Scarica le nuove lezioni generate dal server.
  Future<({int n, List<Map<String, dynamic>> lezioni})> lezioni(int da) async {
    final r = await get('/api/lezioni?da=$da');
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final l = (j['lezioni'] as List? ?? []).cast<Map<String, dynamic>>();
    return (n: (j['n'] ?? da) as int, lezioni: l);
  }
}
