import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:aehtra_core/aehtra_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

http.Response json(Object o) => http.Response.bytes(utf8.encode(jsonEncode(o)), 200);

Server serverFinto({String? risposta}) => Server(
      client: MockClient((req) async {
        if (req.url.path == '/api/maestro') {
          return risposta == null
              ? json({'off': true})
              : json({'a': risposta});
        }
        if (req.url.path == '/api/lezioni') {
          return json({
                'n': 2,
                'lezioni': [
                  {'q': 'Che cos\'è il deserto?', 'a': 'Una zona molto arida.'},
                  {'q': 'rotto', 'a': 5},
                ]
              });
        }
        return http.Response('', 404);
      }),
    );

Aehtra nuova(Archivio arc, Server s) =>
    Aehtra(memoria: Memoria(arc), server: s, contenuti: Contenuti(Directory.systemTemp, arc, s));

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

  test('il Maestro insegna e la seconda volta risponde Aehtra', () async {
    final a = nuova(ArchivioInMemoria(), serverFinto(risposta: 'Un insieme di neuroni artificiali.'));
    final r1 = await a.rispondi('Che cos\'è una rete neurale?');
    expect(r1.fonte, Fonte.maestro);
    final r2 = await a.rispondi('che cos\'è una rete neurale');
    expect(r2.fonte, Fonte.memoria);
    expect(r2.testo, r1.testo);
    expect(a.memoria.autonomia, 50);
  });

  test('senza Maestro e senza rete spiega il motivo', () async {
    final a = nuova(ArchivioInMemoria(), serverFinto());
    final r = await a.rispondi('Perché il cielo è blu?');
    expect(r.fonte, Fonte.nessuna);
    expect(r.testo, contains('Maestro'));
  });

  test('le lezioni scaricate scartano quelle rovinate', () async {
    final a = nuova(ArchivioInMemoria(), serverFinto());
    expect(await a.scaricaLezioni(), 1);
    expect(a.memoria.ultimaLezione, 2);
  });

  test('una rete con file della misura sbagliata viene rifiutata', () {
    final meta = utf8.encode(jsonEncode({'V': 4, 'C': 2, 'd': 2, 'H': 2, 'vocab': []}));
    expect(Nlm.daFile(meta, Uint8List.fromList([1, 2, 3])), isNull);
  });
}

