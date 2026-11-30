import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:aehtra_core/aehtra_core.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Parlare con Aehtra a voce (30/11/2026).
///
/// - [Dettatura]: il riconoscimento vocale dell'iPhone trasforma in testo
///   quello che dici (stessa libreria della dettatura nel gioco AFFINITY).
/// - [Lettore]: legge ad alta voce le risposte con la voce di Aehtra, sintetizzata
///   sul pod. Il testo viene diviso in frasi: la prima suona appena è pronta e
///   intanto si prepara la successiva, così non si aspetta tutta la risposta.
class Dettatura {
  static final SpeechToText _stt = SpeechToText();
  static bool? _pronta;

  static Future<bool> prepara() async {
    if (_pronta == true) return true;
    try {
      _pronta = await _stt.initialize(onError: (_) {}, onStatus: (_) {});
    } catch (_) {
      _pronta = false;
    }
    return _pronta!;
  }

  static bool get ascolta => _stt.isListening;

  /// Ascolta una frase: [onTesto] riceve il testo man mano, con finito=true
  /// quando hai smesso di parlare (2 secondi di pausa) o dopo 60 secondi.
  static Future<void> avvia(void Function(String testo, bool finito) onTesto) async {
    await _stt.listen(
      onResult: (SpeechRecognitionResult r) => onTesto(r.recognizedWords, r.finalResult),
      localeId: 'it_IT',
      listenFor: const Duration(seconds: 60),
      pauseFor: const Duration(seconds: 2),
      listenOptions: SpeechListenOptions(partialResults: true, cancelOnError: true),
    );
  }

  static Future<void> ferma() async {
    try {
      await _stt.stop();
    } catch (_) {}
  }
}

class Lettore {
  Lettore(this._modello);
  final Modello _modello;
  final AudioPlayer _player = AudioPlayer()..setReleaseMode(ReleaseMode.stop);
  int _giro = 0; // cambia a ogni nuova lettura o stop: le vecchie si fermano da sole

  /// true mentre sta leggendo una risposta.
  bool parlando = false;
  void Function()? onCambio;

  /// Divide il testo in frasi brevi (al massimo ~300 caratteri ciascuna).
  static List<String> frasi(String testo) {
    final pulito = testo
        .replaceAll(RegExp(r'[*_#`>]'), '')
        .replaceAll(RegExp(r'\[([^\]]*)\]\([^)]*\)'), r'$1')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final pezzi = RegExp(r'[^.!?…]+[.!?…]+["»”]?|[^.!?…]+$').allMatches(pulito).map((m) => m[0]!.trim());
    final out = <String>[];
    var corrente = '';
    for (final p in pezzi) {
      if (p.isEmpty) continue;
      if (corrente.isEmpty) {
        corrente = p;
      } else if (corrente.length + p.length < 140) {
        corrente = '$corrente $p'; // frasi molto corte insieme: suonano più naturali
      } else {
        out.add(corrente);
        corrente = p;
      }
    }
    if (corrente.isNotEmpty) out.add(corrente);
    return out
        .expand((f) => f.length <= 300
            ? [f]
            : RegExp(r'.{1,300}(\s|$)').allMatches(f).map((m) => m[0]!.trim()).where((s) => s.isNotEmpty))
        .toList();
  }

  /// Legge [testo] ad alta voce. Restituisce un messaggio d'errore se la voce
  /// non è disponibile (pod spento, voce ancora in caricamento), altrimenti null.
  Future<String?> leggi(String testo) async {
    await ferma();
    final giro = ++_giro;
    final elenco = frasi(testo);
    if (elenco.isEmpty) return null;
    _imposta(true);
    try {
      Future<Uint8List> prossima = _modello.parla(elenco.first);
      for (var i = 0; i < elenco.length; i++) {
        final audio = await prossima;
        if (giro != _giro) return null;
        if (i + 1 < elenco.length) prossima = _modello.parla(elenco[i + 1]);
        final fine = Completer<void>();
        final sub = _player.onPlayerComplete.listen((_) {
          if (!fine.isCompleted) fine.complete();
        });
        // Su iOS il lettore deve riconoscere il formato: passandogli i byte
        // grezzi non capiva che era un WAV e non suonava nulla (30/11/2026).
        // Si salva quindi ogni frase in un file .wav temporaneo e si suona quello.
        final file = await _fileTemporaneo(i % 3);
        await file.writeAsBytes(audio, flush: true);
        await _player.play(DeviceFileSource(file.path));
        await Future.any([fine.future, _attendiStop(giro)]);
        await sub.cancel();
        if (giro != _giro) return null;
      }
      return null;
    } catch (e) {
      if (e is String) return e;
      final testo = e.toString();
      return 'La voce di Aehtra non è disponibile: ${testo.length > 160 ? testo.substring(0, 160) : testo}';
    } finally {
      if (giro == _giro) _imposta(false);
    }
  }

  Directory? _cartella;
  Future<File> _fileTemporaneo(int n) async {
    _cartella ??= await getTemporaryDirectory();
    return File('${_cartella!.path}/aehtra_voce_$n.wav');
  }

  Future<void> _attendiStop(int giro) async {
    while (giro == _giro) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  Future<void> ferma() async {
    _giro++;
    try {
      await _player.stop();
    } catch (_) {}
    _imposta(false);
  }

  void _imposta(bool v) {
    if (parlando == v) return;
    parlando = v;
    onCambio?.call();
  }

  void chiudi() {
    _giro++;
    _player.dispose();
  }
}
