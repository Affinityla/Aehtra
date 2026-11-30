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

  /// Legge [testo] ad alta voce tutto insieme. Restituisce un messaggio
  /// d'errore se la voce non è disponibile, altrimenti null a lettura finita.
  Future<String?> leggi(String testo) async {
    await inizia();
    aggiungi(testo);
    return concludi();
  }

  // --- Lettura in diretta (streaming, 30/11/2026) ---------------------------
  // inizia() → aggiungi(testoFinora) a ogni pezzo → concludi(): ogni frase
  // completa viene sintetizzata e suonata appena pronta, mentre Aehtra sta
  // ancora scrivendo il resto.
  final List<_Frase> _coda = [];
  int _consumato = 0;
  bool _chiusa = true;
  Completer<void>? _novita;
  Completer<String?>? _finito;

  Future<void> inizia() async {
    await ferma();
    _giro++;
    _coda.clear();
    _consumato = 0;
    _chiusa = false;
    _finito = Completer<String?>();
    _ciclo(_giro);
  }

  /// [testoFinora] è tutto il testo scritto finora: si prendono le frasi nuove
  /// già concluse (punto, ! o ? seguiti da spazio).
  void aggiungi(String testoFinora, {bool tutto = false}) {
    if (_chiusa || testoFinora.length <= _consumato) return;
    final nuovo = testoFinora.substring(_consumato);
    var fine = nuovo.length;
    if (!tutto) {
      final m = RegExp(r'[.!?…]["»”)]?\s').allMatches(nuovo);
      if (m.isEmpty) return;
      fine = m.last.end;
      if (fine < 40 && !nuovo.contains('\n')) return; // aspetta un pezzo più lungo all'inizio
    }
    final pezzo = nuovo.substring(0, fine);
    _consumato += fine;
    _coda.addAll(frasi(pezzo).map(_Frase.new));
    _segnala();
  }

  /// Il testo è finito: legge anche l'ultimo pezzo. Il Future si completa
  /// quando ha finito di parlare (null) o con il messaggio d'errore.
  Future<String?> concludi([String? testoCompleto]) {
    if (testoCompleto != null) aggiungi(testoCompleto, tutto: true);
    _chiusa = true;
    _segnala();
    return _finito?.future ?? Future.value(null);
  }

  void _segnala() {
    final n = _novita;
    if (n != null && !n.isCompleted) n.complete();
  }

  Future<void> _ciclo(int giro) async {
    _imposta(true);
    String? errore;
    try {
      var i = 0;
      while (giro == _giro) {
        if (_coda.isEmpty) {
          if (_chiusa) break;
          _novita = Completer<void>();
          await Future.any([_novita!.future, _attendiStop(giro)]);
          continue;
        }
        final frase = _coda.removeAt(0);
        final audio = await (frase.audio ??= _modello.parla(frase.testo));
        if (giro != _giro) break;
        // mentre questa suona, si prepara già la successiva
        if (_coda.isNotEmpty) _coda.first.audio ??= _modello.parla(_coda.first.testo);
        // Su iOS il lettore deve riconoscere il formato: con i byte grezzi
        // non suonava nulla. Ogni frase va in un file .wav temporaneo.
        final file = await _fileTemporaneo(i++ % 3);
        await file.writeAsBytes(audio, flush: true);
        final fine = Completer<void>();
        final sub = _player.onPlayerComplete.listen((_) {
          if (!fine.isCompleted) fine.complete();
        });
        // Dopo il microfono iOS tende a mandare l'audio all'auricolare (quasi
        // muto): si chiede ogni volta l'altoparlante.
        try {
          await _player.setAudioContext(AudioContextConfig(route: AudioContextConfigRoute.speaker).build());
        } catch (_) {}
        await _player.play(DeviceFileSource(file.path));
        await Future.any([fine.future, _attendiStop(giro)]);
        await sub.cancel();
      }
    } catch (e) {
      if (e is String) {
        errore = e;
      } else {
        final testo = e.toString();
        errore = 'La voce di Aehtra non è disponibile: ${testo.length > 160 ? testo.substring(0, 160) : testo}';
      }
    } finally {
      if (giro == _giro) _imposta(false);
      final f = _finito;
      if (f != null && !f.isCompleted) f.complete(errore);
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
    _chiusa = true;
    _segnala();
    final f = _finito;
    if (f != null && !f.isCompleted) f.complete(null);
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

class _Frase {
  _Frase(this.testo);
  final String testo;
  Future<Uint8List>? audio;
}
