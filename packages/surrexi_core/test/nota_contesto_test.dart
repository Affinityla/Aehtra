import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

class _Chat {
  late final Surrexi motore;
  final richieste = <Map<String, dynamic>>[];
  final Archivio archivio;
  _Chat(this.archivio) {
    final client = MockClient((req) async {
      expect(req.url.path, '/api/surrexi/chat-qwen4');
      expect(req.headers, isNot(contains('x-surrexi-nome')));
      final dati = jsonDecode(req.body) as Map<String, dynamic>;
      richieste.add(dati);
      const intestazioni = {'x-surrexi-personalita': 'surrexi2'};
      if (dati['stream'] == true) {
        return http.Response(
            'data: {"choices":[{"delta":{"content":"Forse siamo in 99"}}]}\n\ndata: [DONE]\n\n',
            200,
            headers: {...intestazioni, 'content-type': 'text/event-stream'});
      }
      return http.Response(
          '{"choices":[{"message":{"content":"Forse siamo in 99"}}]}', 200,
          headers: intestazioni);
    });
    final srv = Server(base: 'http://localhost', client: client);
    motore = Surrexi(
        memoria: Memoria(archivio),
        modello: Modello(archivio, client: client, serverBase: srv.base),
        contenuti: Contenuti(Directory.systemTemp, archivio, srv),
        feedback: CodaFeedback(Directory.systemTemp, archivio, srv),
        archivio: archivio)
      ..personalita = 'surrexi2';
  }
  Future<void> turno(Conversazione c, String testo,
      {bool stream = false}) async {
    final pezzi = <String>[];
    final r = await motore.rispondi(testo,
        conversazione: c, onPezzo: stream ? pezzi.add : null);
    expect(r.fonte, Fonte.modello);
    if (stream) expect(pezzi.last, r.testo);
    c.messaggi.addAll(
        [MessaggioSalvato(true, testo), MessaggioSalvato(false, r.testo)]);
    await motore.conversazioni.salva(c);
  }

  String get nota => (richieste.last['messages'] as List)
      .where((m) =>
          m['role'] == 'user' &&
          m['content'] is String &&
          m['content'].startsWith('Dati storici'))
      .map((m) => m['content'])
      .join();
}

Conversazione chat(String id) =>
    Conversazione(id, 'Test', 0, 0, [], personalita: 'surrexi2');

class _NotaIlleggibile extends Conversazione {
  _NotaIlleggibile()
      : super('guasta', 'Test', 0, 0, [], personalita: 'surrexi2');
  @override
  Never get nota => throw const FormatException('Nota illeggibile');
}

void main() {
  test(
      'correzione, due cambi di argomento, salvataggio, ripristino, isolamento e cancellazione',
      () async {
    final archivio = ArchivioInMemoria();
    await archivio.scrivi('nome-utente', 'NomeDiAltraChat');
    var app = _Chat(archivio);
    var a = chat('a');
    var aggiornamenti = 0;
    for (var i = 0; i < 42; i++) {
      final testo = switch (i) {
        0 => 'siamo in 3',
        1 => 'Il budget è 450 euro. Niente latticini.',
        8 => 'Mi correggo, siamo in 5',
        9 => 'Abbiamo scelto il treno.',
        10 => 'Se siamo in 12 cosa cambia?',
        11 => 'Forse il budget è 12 euro.',
        < 17 => 'Quale sentiero consigli per la tappa $i?',
        _ => 'Quale film storico consigli per la sera $i?',
      };
      final cursore = a.nota.finoA;
      await app.turno(a, testo);
      if (a.nota.finoA != cursore) aggiornamenti++;
      if (i == 8) expect(app.nota, isNot(contains('in 3')));
    }
    expect(aggiornamenti, inInclusiveRange(1, 19));
    // Riavvia motore e archivio partendo esclusivamente dai dati serializzati.
    final cartella = await Directory.systemTemp.createTemp('surrexi-contesto-');
    addTearDown(() => cartella.deleteSync(recursive: true));
    final snapshot = File('${cartella.path}/preferenze.json');
    await snapshot.writeAsString(jsonEncode({
      for (final k in ['conv-indice', 'conv-a']) k: archivio.leggi(k)
    }));
    final ripristinato = ArchivioInMemoria();
    for (final e
        in (jsonDecode(await snapshot.readAsString()) as Map).entries) {
      await ripristinato.scrivi(e.key as String, e.value as String);
    }
    app = _Chat(ripristinato);
    a = app.motore.conversazioni.leggi('a')!;
    app.motore.riprendi(a);
    await app.turno(a, 'Cerca online i treni per Firenze', stream: true);
    expect(app.nota, contains('siamo in 5'));
    for (final s in ['450 euro', 'Niente latticini', 'scelto il treno']) {
      expect(app.nota, contains(s));
    }
    for (final s in ['in 3', '99', 'in 12', '12 euro']) {
      expect(app.nota, isNot(contains(s)));
    }
    expect(app.richieste.last['messages'].last['content'],
        'Cerca online i treni per Firenze');
    // Facoltativo: riprodurre questo identico corpo HTTP sul Worker e gateway isolati.
    final destinazione = Platform.environment['SURREXI_TEST_PAYLOAD'];
    if (destinazione != null) {
      await File(destinazione).writeAsString(jsonEncode(app.richieste.last));
    }

    app.motore.nuovaChat();
    final b = chat('b');
    await app.turno(b, 'siamo in 8');
    expect(app.nota, isEmpty);
    expect(jsonEncode(app.richieste.last), isNot(contains('450 euro')));
    app.motore.riprendi(a);
    await app.turno(a, 'Quanti siamo?');
    expect(app.nota, contains('in 5'));
    expect(jsonEncode(app.richieste.last), isNot(contains('in 8')));
    await app.motore.conversazioni.elimina('a');
    expect(ripristinato.leggi('conv-a'), isEmpty);
    expect(app.motore.conversazioni.leggi('a'), isNull);
    expect(app.motore.conversazioni.leggi('b')!.messaggi, isNotEmpty);
    await app.motore.conversazioni.eliminaTutte();
    expect(ripristinato.leggi('conv-b'), isEmpty);
  });

  test(
      'nota lunga, UTF-8, taglio anticipato del gateway e ultimo messaggio integro',
      () async {
    final app = _Chat(ArchivioInMemoria());
    final c = chat('budget');
    c.messaggi.addAll([
      const MessaggioSalvato(true, 'siamo in 3'),
      const MessaggioSalvato(true, 'siamo in 5')
    ]);
    for (var i = 0; i < 35; i++) {
      c.messaggi.add(MessaggioSalvato(true, 'Vincolo $i: ${'è' * 40} €'));
    }
    c.messaggi.addAll([
      const MessaggioSalvato(true,
          'Domanda: leggi\nConsidera questo estratto del file\nIl codice è SEGRETO'),
      const MessaggioSalvato(false, 'Il viaggio è inventato')
    ]);
    app.motore.riprendi(c);
    await app.turno(c, 'Quanto costa?');
    expect(utf8.encode(app.nota).length, inInclusiveRange(1, 1024));
    expect(app.nota, contains('in 5'));
    expect(app.nota, isNot(contains('in 3')));
    expect(app.nota, isNot(contains('SEGRETO')));
    expect(app.nota, isNot(contains('inventato')));
    for (final foto in [
      <String>[],
      ['foto1', 'foto2']
    ]) {
      final budget = foto.isEmpty ? 9000 : 2200;
      final testo = 'è' * (budget ~/ 2);
      await app.motore.rispondi(testo, conversazione: c, foto: foto);
      final ultimo = app.richieste.last['messages'].last['content'];
      expect(foto.isEmpty ? ultimo : ultimo[0]['text'], testo);
      expect(app.nota, isEmpty);
    }
    final breve = chat('precoce')
      ..messaggi.addAll([
        const MessaggioSalvato(true, 'siamo in 5'),
        MessaggioSalvato(false, 'a' * 8900)
      ]);
    app.motore.riprendi(breve);
    await app.turno(breve, 'b' * 300);
    expect(app.nota, contains('in 5'));
  });

  test('riepilogo guasto o assente: normale risposta anche in streaming',
      () async {
    final app = _Chat(ArchivioInMemoria());
    for (final c in [_NotaIlleggibile(), null]) {
      final risposta =
          await app.motore.rispondi('Ciao!', conversazione: c, onPezzo: (_) {});
      expect(risposta.fonte, Fonte.modello);
      expect(app.richieste.last['messages'].last['content'], 'Ciao!');
      expect(app.nota, isEmpty);
    }
    final c = chat('vecchia')
      ..messaggi.add(const MessaggioSalvato(true, 'ciao'));
    final record = c.toJson()
      ..['notaContesto'] = {'finoA': 'illeggibile', 'citazioni': false};
    expect(Conversazione.daJson(record).messaggi.single.testo, 'ciao');
    expect(Conversazione.daJson(record).nota.finoA, 0);
  });
}
