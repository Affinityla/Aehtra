import 'package:aehtra_core/aehtra_core.dart';
import 'package:flutter/services.dart';

/// Versione dell'app mostrata nella schermata «Novità».
const kVersioneApp = '0.18.11';

/// Le novità di questa versione (schermata «Novità», una volta sola per versione).
/// REGOLA (Andrei, 2/12/2026): solo novità del chatbot, cioè cose che vede chi
/// usa Aethra. Mai modifiche al pannello amministratore, ai pod, ai costi o
/// all'addestramento. Ogni versione riparte da una lista nuova: niente novità
/// delle versioni vecchie. Se la lista è vuota la schermata non compare.
const kNovita = <String>[
  'Impostazioni, account e piano: ora c\'è il tasto «Indietro» in alto e si torna indietro anche scorrendo dal bordo sinistro verso destra.',
];

/// Impostazioni dell'app (non del cervello): tema, testo, vibrazione, tutorial.
/// Restano salvate sul telefono.
class Impostazioni {
  final Archivio a;
  Impostazioni(this.a);

  /// 'auto' (chiaro di giorno, scuro la sera), 'chiaro' o 'scuro'.
  String get tema => a.leggi('app-tema') ?? 'auto';
  Future<void> impostaTema(String v) => a.scrivi('app-tema', v);

  /// Fattore della dimensione del testo della chat (0.85–1.4).
  double get testo => double.tryParse(a.leggi('app-testo') ?? '') ?? 1.0;
  Future<void> impostaTesto(double v) => a.scrivi('app-testo', v.toStringAsFixed(2));

  /// Modalità silenziosa: niente vibrazioni né suoni all'arrivo della risposta.
  bool get silenziosa => a.leggi('app-silenziosa') == '1';
  Future<void> impostaSilenziosa(bool v) => a.scrivi('app-silenziosa', v ? '1' : '0');

  bool get tutorialVisto => a.leggi('app-tutorial') == '1';
  Future<void> segnaTutorial() => a.scrivi('app-tutorial', '1');

  bool get novitaViste => a.leggi('app-versione-vista') == kVersioneApp;
  Future<void> segnaNovita() => a.scrivi('app-versione-vista', kVersioneApp);

  String get bozza => a.leggi('app-bozza') ?? '';
  Future<void> salvaBozza(String t) => a.scrivi('app-bozza', t);

  String get conversazioneAperta => a.leggi('app-conv-aperta') ?? '';
  Future<void> impostaConversazioneAperta(String id) => a.scrivi('app-conv-aperta', id);

  /// Vibrazioni leggere, solo se la modalità silenziosa è spenta.
  void vibra([String tipo = 'leggera']) {
    if (silenziosa) return;
    switch (tipo) {
      case 'media':
        HapticFeedback.mediumImpact();
      case 'click':
        HapticFeedback.selectionClick();
      default:
        HapticFeedback.lightImpact();
    }
  }
}
