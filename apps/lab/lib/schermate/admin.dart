import 'dart:convert';

import 'package:aehtra_core/aehtra_core.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../tema.dart';

/// Pannello admin dell'app Aehtra Lab: visibile solo a chi ha la chiave admin
/// in archivio (arriva da sola accedendo con Google col tuo account, vedi
/// schermate/account.dart). Mostra account registrati, stato
/// dell'addestramento di Aehtra e stato del pod, tutto in un colpo solo.
Future<void> apriAdmin(BuildContext context, Aehtra aehtra) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCarta,
      builder: (_) => _Admin(aehtra),
    );

class _Admin extends StatefulWidget {
  final Aehtra aehtra;
  const _Admin(this.aehtra);
  @override
  State<_Admin> createState() => _AdminState();
}

class _AdminState extends State<_Admin> {
  final _http = http.Client();
  Map<String, dynamic>? _dati;
  List<dynamic> _feedback = const [];
  String? _errore;
  bool _carico = true;

  @override
  void initState() {
    super.initState();
    _carica();
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }

  Future<void> _carica() async {
    setState(() {
      _carico = true;
      _errore = null;
    });
    final chiave = widget.aehtra.archivio.leggi('pod-chiave-admin') ?? '';
    if (chiave.isEmpty) {
      setState(() {
        _carico = false;
        _errore = 'Manca la chiave admin: accedi di nuovo con Google.';
      });
      return;
    }
    try {
      final base = widget.aehtra.modello.serverBase;
      final r = await _http
          .get(Uri.parse('$base/api/aehtra/admin?k=${Uri.encodeComponent(chiave)}'))
          .timeout(const Duration(seconds: 20));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      if (r.statusCode != 200 || j['errore'] != null) {
        setState(() {
          _carico = false;
          _errore = (j['errore'] as String?) ?? 'Errore ${r.statusCode}.';
        });
        return;
      }
      setState(() {
        _dati = j;
        _carico = false;
      });
      await _caricaFeedback(base, chiave);
    } catch (_) {
      setState(() {
        _carico = false;
        _errore = 'Connessione non riuscita.';
      });
    }
  }

  /// Gli ultimi feedback ricevuti da Aehtra in chat (conferme e correzioni
  /// di chi le scrive, e scambi salvati per il suo addestramento): stesso
  /// flusso /api/fb/eventi usato anche dal gioco per i suoi enigmi, ma qui
  /// teniamo solo gli eventi di tipo "chat"/"conferma"/"correzione", cioè
  /// quelli che riguardano Aehtra stessa.
  Future<void> _caricaFeedback(String base, String chiave) async {
    try {
      final k = Uri.encodeComponent(chiave);
      final picco = await _http
          .get(Uri.parse('$base/api/fb/eventi?k=$k&da=999999999'))
          .timeout(const Duration(seconds: 15));
      final jPicco = jsonDecode(utf8.decode(picco.bodyBytes)) as Map<String, dynamic>;
      final totale = (jPicco['totale'] as num?)?.toInt() ?? 0;
      final da = totale > 500 ? totale - 500 : 0;
      final r = await _http
          .get(Uri.parse('$base/api/fb/eventi?k=$k&da=$da'))
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final eventi = (j['eventi'] as List?) ?? const [];
      final soloAehtra = eventi
          .whereType<Map>()
          .where((e) => const {'chat', 'conferma', 'correzione'}.contains(e['tipo']))
          .toList()
          .reversed
          .take(20)
          .toList();
      if (!mounted) return;
      setState(() => _feedback = soloAehtra);
    } catch (_) {
      // Niente di grave: il resto del pannello resta comunque utilizzabile.
    }
  }

  String _data(Object? v) {
    if (v == null) return '—';
    try {
      final d = v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : DateTime.parse(v as String);
      final gg = d.day.toString().padLeft(2, '0'), mm = d.month.toString().padLeft(2, '0');
      return '$gg/$mm/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return '—';
    }
  }

  Widget _titolo(String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(t, style: const TextStyle(color: kOro, fontWeight: FontWeight.w700, fontSize: 15)),
      );

  Widget _feedbackRiga(Map e) {
    final tipo = e['tipo'] as String? ?? '';
    final domanda = (e['domanda'] as String?) ?? '';
    final risposta = (e['risposta'] as String?) ?? '';
    final giusta = e['risposta_giusta'] as String?;
    final etichetta = const {
          'chat': 'Scambio in chat',
          'conferma': 'Confermato 👍',
          'correzione': 'Corretto 👎',
        }[tipo] ??
        tipo;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(etichetta, style: const TextStyle(color: kOro, fontSize: 12, fontWeight: FontWeight.w700))),
          Text(_data(e['quando']), style: const TextStyle(color: Colors.white38, fontSize: 11)),
        ]),
        if (domanda.isNotEmpty) Text('D: $domanda', style: const TextStyle(color: Colors.white70, fontSize: 12)),
        if (risposta.isNotEmpty) Text('R: $risposta', style: const TextStyle(color: Colors.white70, fontSize: 12)),
        if (giusta != null && giusta.isNotEmpty)
          Text('Corretta: $giusta', style: const TextStyle(color: Colors.greenAccent, fontSize: 12)),
      ]),
    );
  }

  Widget _riga(String etichetta, String valore) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(etichetta, style: const TextStyle(color: Colors.white60, fontSize: 13))),
          Text(valore, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final d = _dati;
    final addestramento = d?['addestramento'] as Map<String, dynamic>?;
    final pod = d?['pod'] as Map<String, dynamic>?;
    final macchina = d?['macchina'] as Map<String, dynamic>?;
    final account = (d?['account'] as List?) ?? const [];

    return Padding(
      padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.8,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Expanded(
              child: Text('Pannello admin', style: TextStyle(color: kOro, fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            IconButton(onPressed: _carico ? null : _carica, icon: const Icon(Icons.refresh, color: Colors.white60)),
          ]),
          const SizedBox(height: 4),
          if (_carico) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          if (_errore != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('❌ $_errore', style: const TextStyle(color: Colors.white70, fontSize: 13)),
            ),
          if (d != null)
            Expanded(
              child: ListView(children: [
                _titolo('Pod'),
                _riga('Macchina', (macchina?['stato'] as String?) ?? '—'),
                _riga('Ultimo uso in chat', _data(pod?['ultimoUsoChat'])),
                _riga('Ultimo avvio richiesto', _data(pod?['ultimoAvvioRichiesto'])),
                _titolo('Addestramento di Aehtra'),
                _riga('Lezioni totali', '${addestramento?['lezioniTotali'] ?? 0}'),
                _riga('Insegnate da Andrei', '${addestramento?['insegnateDaAndrei'] ?? 0}'),
                _riga('Scambi in chat', '${addestramento?['chatEventi'] ?? 0}'),
                _riga('Enigmi dal gioco', '${addestramento?['giocoEnigmi'] ?? 0}'),
                _riga('Riaddestramenti (LoRA)', '${addestramento?['riaddestramenti'] ?? 0}'),
                _riga('Ultimo riaddestramento', _data(addestramento?['riaddestramentoData'])),
                _titolo('Account registrati (${account.length})'),
                if (account.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Text('Nessuno si è ancora registrato.', style: TextStyle(color: Colors.white60, fontSize: 13)),
                  ),
                for (final a in account)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Icon(a['tipo'] == 'google' ? Icons.account_circle : Icons.badge, size: 16, color: Colors.white38),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${a['nome']}${a['email'] != null && (a['email'] as String).isNotEmpty ? ' · ${a['email']}' : ''}',
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ),
                      Text(_data(a['creato']), style: const TextStyle(color: Colors.white38, fontSize: 12)),
                    ]),
                  ),
                _titolo('Feedback ricevuti da Aehtra'),
                if (_feedback.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Text('Nessun feedback ancora arrivato.', style: TextStyle(color: Colors.white60, fontSize: 13)),
                  ),
                for (final e in _feedback.whereType<Map>()) _feedbackRiga(e),
              ]),
            ),
          const SizedBox(height: 6),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Chiudi')),
        ]),
      ),
    );
  }
}
