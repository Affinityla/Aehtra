import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:aehtra_core/aehtra_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

http.Response json(Object o, [int stato = 200]) => http.Response.bytes(utf8.encode(jsonEncode(o)), stato);

/// Finto server vLLM: ricorda l'ultima richiesta ricevuta.
class ServerFinto {
  Map<String, dynamic>? ultima;
  String? auth;
  String? sessioneRicevuta;
  bool acceso;
  bool podAcceso = true;
  String? percorso;
  int chiamateSalute = 0;
  final ricevuti = <Map<String, dynamic>>[];
  ServerFinto({this.acceso = true});

  http.Client get client => MockClient((req) async {
        if (!acceso) throw const SocketException('spento');
        auth = req.headers['authorization'];
        sessioneRicevuta = req.headers['x-aehtra-sessione'];
        if (req.url.path == '/api/fb/eventi') {
          ricevuti.addAll((jsonDecode(req.body) as List).cast<Map<String, dynamic>>());
          return json({'n': ricevuti.length});
        }
        if (req.url.path == '/salute') {
          chiamateSalute++;
          return json({'pronto': true});
        }
        if (req.url.path == '/api/aehtra/salute') {
          chiamateSalute++;
          return json(podAcceso ? {'pronto': true, 'acceso': true} : {'pronto': false, 'acceso': false});
        }
        if (req.url.path == '/api/aehtra/chat' && !podAcceso) {
          return json({'errore': 'Nessun modello collegato al momento (pod spento).'}, 503);
        }
        if (req.url.path == '/v1/chat/completions' || req.url.path == '/api/aehtra/chat') {
          percorso = req.url.path;
          ultima = jsonDecode(req.body) as Map<String, dynamic>;
          final msgs = ultima!['messages'] as List;
          return json({
            'choices': [
              {
                'message': {'content': '<think>ragiono</think>\nHai scritto: ${msgs.last['content']}'}
              }
            ]
          });
        }
        return json({}, 404);
      });
}

Future<Aehtra> nuova(ServerFinto s, {String url = 'https://pod-8000.proxy.runpod.net/v1/'}) async {
  final arc = ArchivioInMemoria();
  final a = Aehtra(
    memoria: Memoria(arc),
    modello: Modello(arc, client: s.client, serverBase: 'https://srv.test'),
    contenuti: Contenuti(Directory.systemTemp, arc, Server()),
    feedback: CodaFeedback(Directory.systemTemp.createTempSync('fb'), arc, Server(client: s.client)),
    archivio: arc,
  );
  if (url.isNotEmpty) await a.modello.imposta(url: url, chiave: 'segreta');
  return a;
}

void main() {
  test('la memoria ricorda domande simili e sopravvive al riavvio', () async {
    final arc = ArchivioInMemoria();
    final m = Memoria(arc);
    await m.impara('Come funziona internet?', 'Con reti collegate.');
    final dopo = Memoria(arc);
    expect(dopo.quante, 1);
    expect(dopo.ricorda('come funziona internet')?.a, 'Con reti collegate.');
    expect(dopo.ricorda('che ore sono'), isNull);
  });

  test('l\'indirizzo viene ripulito', () async {
    final a = await nuova(ServerFinto());
    expect(a.modello.url, 'https://pod-8000.proxy.runpod.net');
  });

  test('risponde il modello, senza il ragionamento, con la conversazione', () async {
    final s = ServerFinto();
    final a = await nuova(s);
    final r1 = await a.rispondi('Ciao');
    expect(r1.fonte, Fonte.modello);
    expect(r1.testo, 'Hai scritto: Ciao');
    await a.rispondi('Come ti chiami?');
    final msgs = s.ultima!['messages'] as List;
    expect(msgs.first['role'], 'system');
    expect(msgs.first['content'], contains('Aehtra'));
    expect(msgs[1]['role'], 'system');
    expect(msgs.length, 5); // istruzioni + chi scrive + domanda + risposta + domanda
    expect(s.ultima!['model'], 'aehtra');
    expect(s.percorso, '/v1/chat/completions');
    expect(s.auth, 'Bearer segreta');
  });

  test('server spento: risponde con ciò che ricorda', () async {
    final s = ServerFinto();
    final a = await nuova(s);
    await a.rispondi('Che cos\'è il deserto?');
    s.acceso = false;
    final r = await a.rispondi('che cos\'è il deserto');
    expect(r.fonte, Fonte.memoria);
    expect(r.testo, 'Hai scritto: Che cos\'è il deserto?');
    expect(a.storia.last.io, isFalse); // la domanda fallita non resta nella conversazione
  });

  test('senza indirizzo passa dal server, che sa dov\'è il pod', () async {
    final s = ServerFinto();
    final a = await nuova(s, url: '');
    expect(await a.modello.prova(), 'collegamento automatico');
    final r = await a.rispondi('Ciao');
    expect(r.fonte, Fonte.modello);
    expect(s.percorso, '/api/aehtra/chat');
  });

  test('senza sessione non manda l\'header; con una sessione impostata, sì', () async {
    final s = ServerFinto();
    final a = await nuova(s, url: '');
    await a.rispondi('Ciao');
    expect(s.sessioneRicevuta, isNull);
    await a.modello.impostaSessione('abc123');
    await a.rispondi('Ciao di nuovo');
    expect(s.sessioneRicevuta, 'abc123');
  });

  test('pod spento: lo dice e risponde senza modello', () async {
    final s = ServerFinto()..podAcceso = false;
    final a = await nuova(s, url: '');
    await expectLater(a.modello.prova(), throwsA(contains('spenta')));
    final r = await a.rispondi('Perché il cielo è blu?');
    expect(r.fonte, Fonte.nessuna);
    expect(r.testo, contains('pod spento'));
  });

  test('una rete con file della misura sbagliata viene rifiutata', () {
    final meta = utf8.encode(jsonEncode({'V': 4, 'C': 2, 'd': 2, 'H': 2, 'vocab': []}));
    expect(Nlm.daFile(meta, Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('correzioni in coda e poi inviate al server', () async {
    final s = ServerFinto();
    final a = await nuova(s);
    final r = await a.rispondi('Capitale della Francia?');
    await a.correggi('Capitale della Francia?', r.testo, 'Parigi.');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(s.ricevuti.map((e) => e['tipo']), containsAll(['chat', 'correzione']));
    expect(s.ricevuti.last['risposta_giusta'], 'Parigi.');
    expect(await a.feedback.inAttesa(), 0);
    expect(a.memoria.ricorda('capitale della francia')?.a, 'Parigi.');
  });

  test('pod già acceso: battuta vera, tono nel prompt, non tocca la chat, va nel feedback', () async {
    final s = ServerFinto();
    final a = await nuova(s);
    final testo = await a.battutaPersonaggio(personaggioPerId('nova')!, 'ha indovinato al primo tentativo', parola: 'sole');
    expect(testo, contains('ha indovinato al primo tentativo'));
    final msgs = s.ultima!['messages'] as List;
    expect(msgs.first['content'], contains('NOVA'));
    expect(msgs.last['content'], contains('sole'));
    expect(a.storia, isEmpty); // non è una conversazione: non resta in cronologia
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(s.ricevuti.last['tipo'], 'battuta_personaggio');
    expect(s.ricevuti.last['personaggio'], 'nova');
  });

  test('personaggio sconosciuto', () {
    expect(personaggioPerId('nyx'), isNull);
  });

  test('pod spento: frase di default, mai una richiesta di chat (il personaggio non lo accende)', () async {
    final s = ServerFinto()..podAcceso = false;
    final a = await nuova(s, url: '');
    final p = personaggioPerId('atlas')!;
    final testo = await a.battutaPersonaggio(p, 'ha sbagliato tre volte');
    expect(p.frasiDefault, contains(testo));
    expect(s.ultima, isNull); // mai arrivata una richiesta di chat
  });

  test('il controllo del pod resta in cache: niente nuove /salute a ogni battuta', () async {
    final s = ServerFinto()..podAcceso = false;
    final a = await nuova(s, url: '');
    await a.battutaPersonaggio(personaggioPerId('loki')!, 'primo tentativo');
    final dopoUna = s.chiamateSalute;
    await a.battutaPersonaggio(personaggioPerId('loki')!, 'secondo tentativo');
    expect(s.chiamateSalute, dopoUna); // la seconda battuta ha usato la cache
  });

  test('dopo un fallimento della chat (pod spentosi a metà), pausa di un minuto con frase di default', () async {
    final s = ServerFinto();
    final a = await nuova(s);
    await a.battutaPersonaggio(personaggioPerId('loki')!, 'ha sbagliato'); // conferma il pod acceso (in cache)
    s.acceso = false; // ora la chat vera fallisce
    final p = personaggioPerId('loki')!;
    final testo = await a.battutaPersonaggio(p, 'riprova');
    expect(p.frasiDefault, contains(testo));
  });
}
