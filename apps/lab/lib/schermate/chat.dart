import 'package:aehtra_core/aehtra_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../servizi/avvio.dart';
import '../tema.dart';
import 'bolla.dart';

/// La chat con Aehtra. Mostra soltanto: a decidere come rispondere è Aehtra.
class ChatPage extends StatefulWidget {
  const ChatPage({super.key});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _msgs = <Msg>[];
  final _ctl = TextEditingController();
  final _scroll = ScrollController();
  Aehtra? _aehtra;
  bool _occupata = false;
  bool _mostraSug = true;
  int _aggiornati = 0;

  static const _sug = [
    'Cos\'è una variabile in programmazione?',
    'Come funziona internet?',
    'Dammi un consiglio per giocare meglio',
    'Che cos\'è una rete neurale?',
    'Dimmi qualcosa',
  ];

  @override
  void initState() {
    super.initState();
    _msgs.add(Msg(false,
        'Ciao, sono Aehtra 👋\nSono la rete che impara con te. Se non so una cosa la chiedo al Maestro, la imparo e la volta dopo rispondo io.\n\nScrivi qui sotto oppure tocca un suggerimento.'));
    _avvia();
  }

  @override
  void dispose() {
    _ctl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _avvia() async {
    final a = await avviaAehtra();
    if (!mounted) return;
    setState(() => _aehtra = a);
    a.scaricaLezioni().then((_) {
      if (mounted) setState(() {});
    });
    a.aggiornaFile().then((n) {
      if (n > 0 && mounted) setState(() => _aggiornati += n);
    });
  }

  void _giu() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _invia([String? testo]) async {
    final q = (testo ?? _ctl.text).trim();
    final a = _aehtra;
    if (q.isEmpty || a == null || _occupata) return;
    HapticFeedback.lightImpact();
    _ctl.clear();
    setState(() {
      _mostraSug = false;
      _occupata = true;
      _msgs.add(Msg(true, q));
      _msgs.add(Msg(false, 'Aehtra sta pensando…', pensa: true));
    });
    _giu();
    final r = await a.rispondi(q);
    if (r.fonte == Fonte.maestro) HapticFeedback.selectionClick();
    if (!mounted) return;
    setState(() {
      _msgs.removeWhere((x) => x.pensa);
      _msgs.add(Msg.daRisposta(r));
      _occupata = false;
    });
    _giu();
  }

  @override
  Widget build(BuildContext context) {
    final m = _aehtra?.memoria;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kBarra,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Aehtra', style: TextStyle(color: kOro, fontWeight: FontWeight.w700)),
          Text(
            m == null
                ? 'Apro la memoria…'
                : 'Autonoma ${m.autonomia}% · ${m.quante} cose imparate${_aggiornati > 0 ? ' · $_aggiornati file aggiornati' : ''}',
            style: const TextStyle(fontSize: 12, color: Colors.white60),
          ),
        ]),
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(14),
              children: [
                for (final x in _msgs) Bolla(x),
                if (_mostraSug)
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final s in _sug)
                      ActionChip(
                        label: Text(s),
                        backgroundColor: kCarta,
                        side: const BorderSide(color: kViola),
                        onPressed: () => _invia(s),
                      ),
                  ]),
              ],
            ),
          ),
          _barraScrittura(),
        ]),
      ),
    );
  }

  Widget _barraScrittura() => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: const BoxDecoration(
          color: Color(0xF20E0A20),
          border: Border(top: BorderSide(color: Color(0x22FFFFFF))),
        ),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _ctl,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _invia(),
              decoration: InputDecoration(
                hintText: 'Scrivi ad Aehtra…',
                filled: true,
                fillColor: kBarra,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(99), borderSide: BorderSide.none),
              ),
            ),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            radius: 23,
            backgroundColor: kOro,
            child: IconButton(
              icon: const Icon(Icons.send_rounded, color: Color(0xFF10091F)),
              onPressed: _occupata ? null : () => _invia(),
            ),
          ),
        ]),
      );
}
