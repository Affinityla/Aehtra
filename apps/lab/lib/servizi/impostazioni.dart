import 'package:aehtra_core/aehtra_core.dart';
import 'package:flutter/services.dart';

/// Versione dell'app mostrata nella schermata «Novità».
const kVersioneApp = '0.18.7';

/// Le novità di questa versione (schermata «Novità», una volta per versione).
const kNovita = <String>[
  'Pannello amministratore: si apre anche se il riepilogo non arriva e dice il motivo vero (chiave, pod in avvio, server lento) invece di «Connessione non riuscita».',
  'File d\'addestramento: scegli se vanno ad Aethra (chat) o ad AFFINITY (enigmi); l\'elenco mostra la destinazione di ogni file.',
  'Costi: tasto «Aggiungi saldo su RunPod» che apre la pagina per ricaricare.',
  'Scheda Pod: elenco dei pod a tendina, con filtri per costo e capacità (anche per comprarne uno), e il saldo RunPod nei costi.',
  'Pannello admin, scheda Pod: puoi comprare un pod nuovo (scegli la GPU col prezzo) ed eliminare quelli spenti che non usi.',
  'Aethra ora è solo Aethra: in chat non parla più del gioco e il pannello admin non ha più gli enigmi.',
  'Aethra ricorda la foto anche nelle domande dopo: «Altro?» ora funziona.',
  'Puoi mandare fino a 3 foto insieme, ritagliarle, ingrandirle e aggiungere una didascalia.',
  'Tieni premuta una risposta: sotto compaiono pollici, copia, condividi, ascolta, chiedi di nuovo, correggi e segnala.',
  'Tasto per fermare la risposta mentre Aethra scrive.',
  'Le conversazioni restano salvate: scorri dal bordo sinistro per lo storico, con la ricerca.',
  'Nuovo menu con tono, lunghezza, tipo di risposta, lingua, tema e dimensione del testo.',
  'La tastiera resta aperta dopo l\'invio e la bozza non si perde se chiudi l\'app.',
  'Messaggi chiari quando sei offline o Aethra si sta accendendo, con il tasto «riprova».',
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
