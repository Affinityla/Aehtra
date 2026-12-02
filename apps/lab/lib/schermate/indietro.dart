import 'package:flutter/material.dart';

import '../tema.dart';

/// Schermate che si aprono dal basso (impostazioni, account, piano, pod, amministratore):
/// 2/12/2026, prima non c'era modo visibile di tornare indietro. Qui si aggiungono
///  - un tasto «‹ Indietro» in alto,
///  - il gesto: si trascina verso destra partendo dal bordo sinistro dello schermo.
/// Il trascinamento verso il basso della scheda resta com'era.
class ConIndietro extends StatefulWidget {
  final Widget child;
  const ConIndietro({super.key, required this.child});

  @override
  State<ConIndietro> createState() => _ConIndietroState();
}

class _ConIndietroState extends State<ConIndietro> {
  double _spostato = 0;
  bool _fatto = false;

  void _chiudi() {
    if (_fatto) return;
    _fatto = true;
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Column(mainAxisSize: MainAxisSize.min, children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _chiudi,
            icon: const Icon(Icons.arrow_back_ios_new, size: 14, color: kOro),
            label: const Text('Indietro', style: TextStyle(color: kOro, fontSize: 14)),
          ),
        ),
        Flexible(child: widget.child),
      ]),
      // striscia sottile sul bordo sinistro: il gesto parte da qui
      Positioned(
        left: 0,
        top: 48,
        bottom: 0,
        width: 22,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (_) => _spostato = 0,
          onHorizontalDragUpdate: (d) {
            _spostato += d.delta.dx;
            if (_spostato > 60) _chiudi();
          },
          onHorizontalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) > 500) _chiudi();
          },
        ),
      ),
    ]);
  }
}
