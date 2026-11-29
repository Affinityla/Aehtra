import 'package:aehtra_core/aehtra_core.dart';
import 'package:flutter/material.dart';
import '../tema.dart';

/// Un messaggio della chat.
class Msg {
  final bool io;
  final String testo;
  final String? nota;
  final bool pensa;
  Msg(this.io, this.testo, {this.nota, this.pensa = false});

  /// Messaggio di Aehtra con la nota giusta secondo da dove arriva la risposta.
  factory Msg.daRisposta(Risposta r) => Msg(false, r.testo, nota: switch (r.fonte) {
        Fonte.memoria => '📴 senza collegamento: ti dico ciò che ricordo',
        Fonte.rete => '📴 senza collegamento: frase della mia piccola rete',
        Fonte.modello || Fonte.nessuna => null,
      });
}

class Bolla extends StatelessWidget {
  final Msg msg;
  const Bolla(this.msg, {super.key});

  @override
  Widget build(BuildContext context) {
    final x = msg;
    final bolla = Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .78),
        decoration: BoxDecoration(
          color: x.io ? kMiaBolla : kCarta.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(18),
          border: x.io ? null : Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (x.nota != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(x.nota!, style: const TextStyle(fontSize: 11.5, color: kOro)),
            ),
          Text(x.testo,
              style: TextStyle(
                  fontSize: 15,
                  height: 1.35,
                  fontStyle: x.pensa ? FontStyle.italic : FontStyle.normal,
                  color: x.pensa ? Colors.white60 : Colors.white)),
        ]),
      );
    if (x.io) return Align(alignment: Alignment.centerRight, child: bolla);
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Padding(
        padding: const EdgeInsets.only(right: 6, bottom: 6),
        child: CircleAvatar(
          radius: 14,
          backgroundImage: AssetImage(x.pensa ? kImgPersonaggio('aehtra', 'parla') : kImgAehtraViso),
        ),
      ),
      Flexible(child: bolla),
    ]);
  }
}
