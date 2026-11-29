import 'dart:convert';
import 'dart:io';
import 'archivio.dart';
import 'contenuti.dart';
import 'memoria.dart';
import 'nlm.dart';
import 'server.dart';

/// Da dove arriva una risposta di Aehtra.
enum Fonte {
  /// Ricordata: l'aveva già imparata (conta come autonoma).
  memoria,

  /// Frase composta dalla sua rete linguistica.
  rete,

  /// Il Maestro non risponde e lei dice quel che sa con la sua rete.
  reteRiserva,

  /// Chiesta al Maestro e imparata in quel momento.
  maestro,

  /// Nessuna risposta (errore o niente da dire).
  nessuna,
}

class Risposta {
  final String testo;
  final Fonte fonte;
  const Risposta(this.testo, this.fonte);
}

/// Aehtra, la IA centrale: è l'unico punto da cui le app passano.
///
/// Oggi: memoria + rete linguistica + Maestro. In futuro qui sotto lavoreranno
/// anche i bot (Autore, ClueForge, calibratore) e i personaggi, guidati da lei.
class Aehtra {
  final Memoria memoria;
  final Server server;
  final Contenuti contenuti;
  Nlm? rete;

  Aehtra({required this.memoria, required this.server, required this.contenuti, this.rete});

  /// Prepara Aehtra: [cartella] è dove tenere i file scaricati dal server.
  static Future<Aehtra> avvia({required Archivio archivio, required Directory cartella, Server? server}) async {
    final s = server ?? Server();
    final a = Aehtra(memoria: Memoria(archivio), server: s, contenuti: Contenuti(cartella, archivio, s));
    await a.ricaricaFile();
    return a;
  }

  /// Rilegge rete e conoscenza di base dai file già scaricati.
  Future<void> ricaricaFile() async {
    try {
      final j = await contenuti.file('nlm.json');
      final b = await contenuti.file('nlm.bin');
      if (j != null && b != null) {
        rete = Nlm.daFile(await j.readAsBytes(), await b.readAsBytes()) ?? rete;
      }
    } catch (_) {}
    try {
      final f = await contenuti.file('lezioni.json');
      if (f != null) memoria.caricaBase(jsonDecode(utf8.decode(await f.readAsBytes())) as List);
    } catch (_) {}
  }

  /// Scarica le nuove lezioni del Maestro. Restituisce quante ne ha imparate.
  Future<int> scaricaLezioni() async {
    try {
      final r = await server.lezioni(memoria.ultimaLezione);
      var n = 0;
      for (final l in r.lezioni) {
        final q = l['q'], a = l['a'];
        if (q is String && a is String) {
          await memoria.impara(q, a);
          n++;
        }
      }
      if (r.lezioni.isNotEmpty) await memoria.salvaUltimaLezione(r.n);
      return n;
    } catch (_) {
      return 0;
    }
  }

  /// Aggiorna i file dal server; se ne arrivano di nuovi li ricarica. Restituisce quanti.
  Future<int> aggiornaFile() async {
    final n = await contenuti.aggiorna();
    if (n > 0) await ricaricaFile();
    return n;
  }

  /// Vero se la domanda chiede ad Aehtra di parlare da sola.
  static bool chiedeDiParlare(String q) => q.toLowerCase().trim().startsWith('dimmi qualcosa');

  /// Risponde a una domanda: prima la memoria, poi la rete, poi il Maestro.
  Future<Risposta> rispondi(String domanda) async {
    final q = domanda.trim();
    if (q.isEmpty) return const Risposta('', Fonte.nessuna);

    final ricordo = memoria.ricorda(q);
    if (ricordo != null) {
      await memoria.segna('auto');
      return Risposta(ricordo.a, Fonte.memoria);
    }

    if (chiedeDiParlare(q)) {
      final f = await parlaDaSola(q);
      return f == null
          ? const Risposta('Non ho ancora imparato abbastanza parole. Riprova tra poco.', Fonte.nessuna)
          : Risposta(f, Fonte.rete);
    }

    try {
      final a = await server.chiediMaestro(q);
      await memoria.impara(q, a);
      await memoria.segna('maestro');
      return Risposta(a, Fonte.maestro);
    } catch (e) {
      final f = await parlaDaSola(q);
      if (f != null) return Risposta(f, Fonte.reteRiserva);
      return Risposta(e is String ? e : 'Non riesco a collegarmi. Riprova tra poco.', Fonte.nessuna);
    }
  }

  /// La rete compone una frase partendo da una parola della domanda.
  Future<String?> parlaDaSola(String q) async {
    final n = rete;
    if (n == null) return null;
    final parole = RegExp(r"[a-zà-ÿ]{4,}").allMatches(q.toLowerCase()).map((m) => m[0]!).toList()
      ..remove('dimmi')
      ..remove('qualcosa');
    parole.shuffle();
    for (final w in [...parole.take(2), null]) {
      final f = await n.parla(w);
      if (f != null) return f;
    }
    return null;
  }
}
