import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';
import 'surrexi_test.dart' show ServerFinto, nuova;

class _ServerChat extends ServerFinto {
  final inviate = <Map<String, dynamic>>[];
  final iniziata = Completer<void>();
  final termina = Completer<void>();

  @override
  http.Client get client => MockClient((r) async {
    final body = jsonDecode(r.body) as Map<String, dynamic>;
    inviate.add(body);
    final domanda = (body['messages'] as List).last['content'];
    if (domanda == 'In attesa') {
      iniziata.complete();
      await termina.future;
    }
    return http.Response(
      jsonEncode({'choices': [{'message': {'content': 'risposta $domanda'}}]}),
      200,
      headers: {if (domanda != 'vecchio server') 'x-surrexi-personalita': body['personalita'] as String},
    );
  });
}

void main() {
  test('La risposta tardiva e la memoria offline non attraversano la scelta', () async {
    final server = _ServerChat();
    final a = await nuova(server, url: '');
    final vecchia = Conversazione.daJson({'id':'prima'});
    expect(vecchia.personalita, 'surrexi');
    a.riprendi(vecchia);
    final prima = a.rispondi('In attesa');
    await server.iniziata.future;
    a.nuovaChat();
    a.personalita = 'allusive';
    final seconda = await a.rispondi('Gioco', onPezzo: (_) {});
    expect(seconda.testo, 'risposta Gioco');
    server.termina.complete();
    await prima;
    expect(a.storia.map((t) => t.testo), ['Gioco','risposta Gioco']);
    expect(server.inviate.last['stream'], true);
    expect(server.inviate.last['personalita'], 'allusive');
    expect(jsonEncode(server.inviate.last['messages']), isNot(contains('In attesa')));
    expect(a.memoria.ricorda('Gioco'), isNull);
    await a.memoria.impara('vecchio server', 'Privato di Surrexi');
    final err = await a.rispondi('vecchio server');
    expect(err.fonte, Fonte.nessuna);
    expect(err.testo, contains('Allusive'));
    final salvata = Conversazione('gioco','Gioco',1,1,[],personalita:'allusive');
    a.riprendi(Conversazione.daJson(salvata.toJson()));
    expect(a.personalita, 'allusive');
  });
}
