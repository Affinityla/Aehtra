import 'dart:typed_data';
import 'package:aehtra_core/aehtra_core.dart';
import 'package:flutter/material.dart';
import '../tema.dart';

/// Un messaggio della chat.
class Msg {
  final bool io;
  final String testo;
  final String? nota;
  final bool pensa;
  /// Per le risposte di Aehtra: la domanda a cui rispondono (serve per correggerle).
  final String? domanda;
  /// Risposta che Aehtra sta ancora scrivendo (streaming).
  final bool inDiretta;
  /// Foto mandata con il messaggio (solo per mostrarla nella bolla).
  final Uint8List? foto;
  Msg(this.io, this.testo, {this.nota, this.pensa = false, this.domanda, this.inDiretta = false, this.foto});

  /// Messaggio di Aehtra con la nota giusta secondo da dove arriva la risposta.
  factory Msg.daRisposta(Risposta r, String domanda) => Msg(false, r.testo, domanda: domanda, nota: switch (r.fonte) {
        Fonte.memoria => '📴 senza collegamento: ti dico ciò che ricordo',
        Fonte.rete => '📴 senza collegamento: frase della mia piccola rete',
        Fonte.modello || Fonte.nessuna => null,
      });
}

class Bolla extends StatelessWidget {
  final Msg msg;
  final VoidCallback? onTieniPremuto;
  const Bolla(this.msg, {super.key, this.onTieniPremuto});

  @override
  Widget build(BuildContext context) {
    final x = msg;
    final contenuto = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (x.foto != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          // Tocca la foto per vederla a tutto schermo e ingrandirla.
          child: GestureDetector(
            onTap: () => apriFoto(context, x.foto!),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.memory(x.foto!, width: 200, fit: BoxFit.cover, cacheWidth: 400),
            ),
          ),
        ),
      if (x.nota != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(x.nota!, style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ),
      Text(x.testo,
          style: TextStyle(
              fontSize: 16,
              height: 1.45,
              fontStyle: x.pensa ? FontStyle.italic : FontStyle.normal,
              color: x.pensa ? Colors.white54 : Colors.white.withValues(alpha: 0.93))),
    ]);
    // Stile minimale: i tuoi messaggi in una bolla discreta a destra, le
    // risposte di Aethra come semplice testo a tutta larghezza.
    if (x.io) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .8),
          decoration: BoxDecoration(color: kMiaBolla, borderRadius: BorderRadius.circular(20)),
          child: contenuto,
        ),
      );
    }
    return GestureDetector(
      onLongPress: onTieniPremuto,
      behavior: HitTestBehavior.opaque,
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: contenuto),
    );
  }
}

/// Foto a tutto schermo: si ingrandisce con due dita (o doppio tocco) e si chiude
/// con la X o trascinando verso il basso.
void apriFoto(BuildContext context, Uint8List dati) {
  Navigator.of(context).push(PageRouteBuilder(
    opaque: false,
    barrierColor: Colors.black,
    pageBuilder: (_, __, ___) => _FotoGrande(dati),
    transitionsBuilder: (_, a, __, figlio) => FadeTransition(opacity: a, child: figlio),
  ));
}

class _FotoGrande extends StatefulWidget {
  final Uint8List dati;
  const _FotoGrande(this.dati);
  @override
  State<_FotoGrande> createState() => _FotoGrandeState();
}

class _FotoGrandeState extends State<_FotoGrande> {
  final _ctl = TransformationController();
  double _giu = 0;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  bool get _ingrandita => _ctl.value.getMaxScaleOnAxis() > 1.01;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: (1 - _giu / 400).clamp(0.3, 1.0)),
      body: Stack(children: [
        GestureDetector(
          onDoubleTap: () => setState(() => _ctl.value = _ingrandita ? Matrix4.identity() : (Matrix4.identity()..scale(2.5))),
          onVerticalDragUpdate: _ingrandita ? null : (d) => setState(() => _giu = (_giu + d.delta.dy).clamp(0, 600)),
          onVerticalDragEnd: _ingrandita
              ? null
              : (_) {
                  if (_giu > 120) {
                    Navigator.of(context).pop();
                  } else {
                    setState(() => _giu = 0);
                  }
                },
          child: Transform.translate(
            offset: Offset(0, _giu),
            child: InteractiveViewer(
              transformationController: _ctl,
              minScale: 1,
              maxScale: 6,
              onInteractionEnd: (_) => setState(() {}),
              child: Center(child: Image.memory(widget.dati, fit: BoxFit.contain)),
            ),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: IconButton(
              icon: const Icon(Icons.close, color: Colors.white, size: 30),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ]),
    );
  }
}
