import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'dart:io';
import 'package:surrexi/main.dart';
import 'package:surrexi/servizi/impostazioni.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Percorsi extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String d;
  _Percorsi(this.d);
  @override
  Future<String?> getApplicationSupportPath() async => d;
  @override
  Future<String?> getApplicationDocumentsPath() async => d;
  @override
  Future<String?> getTemporaryPath() async => d;
}

void main() {
  testWidgets('Smonta e riavvia l’app con la nota salvata dalla chat',
      (tester) async {
    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    PathProviderPlatform.instance =
        _Percorsi(Directory.systemTemp.createTempSync('foto').path);
    final messenger = tester.binding.defaultBinaryMessenger;
    for (final name in [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers.global/events'
    ]) {
      messenger.setMockMethodCallHandler(
          MethodChannel(name), (_) async => null);
    }
    messenger.setMockMethodCallHandler(
        const MethodChannel('xyz.luan/audioplayers'), (call) async {
      if (call.method == 'create') {
        final id = call.arguments['playerId'];
        messenger.setMockMethodCallHandler(
            MethodChannel('xyz.luan/audioplayers/events/$id'),
            (_) async => null);
      }
      return null;
    });

    final messaggi = <Map<String, dynamic>>[];
    for (var i = 0; i < 36; i++) {
      final domanda = i == 0
          ? 'siamo in 3'
          : i == 2
              ? 'siamo in 5'
              : i < 18
                  ? 'Parliamo del film $i?'
                  : 'Parliamo del viaggio $i?';
      messaggi.addAll([
        {'io': true, 't': domanda},
        {'io': false, 't': 'Risposta di prova'}
      ]);
    }
    SharedPreferences.setMockInitialValues({
      'app-tutorial': '1',
      'app-versione-vista': kVersioneApp,
      'app-conv-aperta': 'test',
      'conv-indice': '["test"]',
      'conv-test': jsonEncode({
        'id': 'test',
        'personalita': 'surrexi2',
        'messaggi': messaggi,
      }),
    });
    final richieste = <Map<String, dynamic>>[];
    final client = MockClient((req) async {
      if (req.url.path.endsWith('/chat-qwen4')) {
        richieste.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(
            '{"choices":[{"message":{"content":"Ricevuto"}}]}', 200, headers: {
          'content-type': 'application/json',
          'x-surrexi-personalita': 'surrexi2'
        });
      }
      return http.Response('{}', 404);
    });
    Future<void> apri() async {
      await tester.runAsync(() => http.runWithClient(() async {
            await tester.pumpWidget(const SurrexiApp());
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }, () => client));
      await tester.pump();
      expect(
          find.byTooltip('Seleziona personalità: Surrexi 2.0'), findsOneWidget);
    }

    Future<void> invia(String testo) async {
      final prefsCorrenti = await SharedPreferences.getInstance();
      await tester.enterText(find.byType(TextField).last, testo);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Invia'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      for (var i = 0; i < 10; i++) {
        if (richieste.isNotEmpty &&
            richieste.last['messages'].last['content'] == testo &&
            prefsCorrenti.getString('conv-test')!.contains(testo)) break;
        await tester.pump(const Duration(milliseconds: 250));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
      }
      expect(richieste, isNotEmpty);
      expect(richieste.last['messages'].last['content'], testo);
      final dati = (richieste.last['messages'] as List)
          .where((m) =>
              m['role'] == 'user' &&
              m['content'].toString().contains('citazioni_utente'))
          .single;
      expect(dati['content'], contains('in 5'));
      expect(dati['content'], isNot(contains('in 3')));
    }

    await apri();
    await invia('Quanti siamo adesso?');
    final prima = surrexiGlobale;
    final prefs = await SharedPreferences.getInstance();
    final registro = prefs.getString('conv-test')!;
    expect(jsonDecode(registro)['notaContesto']['citazioni'],
        contains('siamo in 5'));
    await tester.pumpWidget(const SizedBox());
    // Ricrea anche il backing store: nessun oggetto della vecchia chat viene riusato.
    SharedPreferences.setMockInitialValues({
      for (final k in prefs.getKeys()) k: prefs.get(k)!,
    });
    await apri();
    expect(identical(prima, surrexiGlobale), isFalse);
    await invia('E dopo aver riaperto?');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
