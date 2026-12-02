import 'package:aehtra_core/aehtra_core.dart';
import 'package:flutter/services.dart';

/// Versione dell'app mostrata nella schermata «Novità».
const kVersioneApp = '0.18.23';

/// Le novità di questa versione (schermata «Novità», una volta sola per versione).
/// REGOLA (Andrei, 2/12/2026): in [kNovita] solo novità del chatbot, cioè cose che
/// vede chi usa Aethra. Le modifiche di sistema (pannello admin, pod, costi,
/// addestramento) vanno in [kNovitaAdmin]: le vede solo l'admin. Ogni versione
/// riparte da liste nuove. Se non c'è niente da mostrare la schermata non compare.
const kNovita = <String>[
  'Conversazione a voce più rapida: Aethra capisce prima che hai finito di parlare (circa un secondo di pausa invece di due).',
  'La voce parte quasi subito: l\'audio arriva a pezzetti mentre Aethra lo genera, senza aspettare la fine della frase.',
  'Conversazione a voce: dopo la prima risposta Aethra torna ad ascoltarti da sola, senza bloccarsi col microfono acceso.',
];

// Novità di sistema (pannello admin, pod, addestramento, costi): le vede solo l'admin,
// nello stesso pannello, sotto quelle della chat (2/12/2026, richiesta di Andrei).
const kNovitaAdmin = <String>[
  'Pod: il tasto si chiama «Riavvia il pod (restart)»: è un riavvio, il disco resta com\'è (non è un reset).',
  'Scheda «Com\'è andata»: durante l\'addestramento mostra la fase vera (non resta più su «esame prima dell\'addestramento»).',
  'Admin riconosciuto anche se all\'apertura dell\'app manca la rete: stato, errori e tasti admin non spariscono più.',
  'File d\'addestramento: tenendo premuto un file compaiono i tasti (elimina, approva, segna già addestrato).',
  'Menu dei tre puntini: «Pannello admin» in cima.',
  'Chi non è admin non vede più se Aethra è accesa o spenta, né gli errori del server o «ti dico ciò che ricordo»: vede solo la risposta.',
  'Addestramento: tasto «Fai solo l\'esame» per misurare Aethra senza addestrarla; il voto compare in «Com\'è andata».',
  'File d\'addestramento: la freccia accanto allo stato ricorda che toccando il file compaiono i tasti; nuovo tasto «Segna già addestrato».',
  'Pod: nuova strada /v1/audio/speech/flusso per la voce a pezzetti (serve riavviare il pod perché la prenda).',
  'Addestramento: se il pod si ferma o viene migrato a metà, il tasto «Addestra adesso» non resta più bloccato su «in corso».',
  'Addestramento: nuova scheda «Com\'è andata» con esame prima e dopo, perdita, voti per materia e verdetto colorato.',
  'Pod: tasti «Copia nome» e «Incolla» nella conferma per eliminare un pod.',
  'Pannello admin: il tasto «Indietro» non finisce più sopra la barra della chat (resta il gesto dal bordo e «Chiudi»).',
  'Pod: la voce si mette in pausa da sola durante gli addestramenti sulle schede sotto 80 GB e poi si riaccende.',
  'Pod: anche l\'adattatore di AFFINITY si salva sul server, così un pod nuovo non lo perde.',
];

/// Le novità da mostrare: per l'admin anche quelle di sistema.
List<String> novitaPer(bool admin) => [...kNovita, if (admin) ...kNovitaAdmin];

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
