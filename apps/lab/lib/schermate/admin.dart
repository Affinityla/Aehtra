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

  /// Aggiunge/modifica/rimuove una voce del registro chiavi API (RunPod,
  /// Cloudflare, Anthropic, Gemini...). È solo un promemoria di quando sono
  /// state create o ruotate: non genera davvero nuove chiavi, va fatto a
  /// mano dalla console del fornitore (RunPod non offre un'API per crearle).
  Future<void> _azioneChiave(Map<String, dynamic> corpo) async {
    final chiave = widget.aehtra.archivio.leggi('pod-chiave-admin') ?? '';
    if (chiave.isEmpty) return;
    try {
      final base = widget.aehtra.modello.serverBase;
      await _http
          .post(
            Uri.parse('$base/api/aehtra/chiavi?k=${Uri.encodeComponent(chiave)}'),
            headers: const {'content-type': 'application/json'},
            body: jsonEncode(corpo),
          )
          .timeout(const Duration(seconds: 15));
      await _carica();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Operazione non riuscita: controlla la connessione.')),
      );
    }
  }

  Future<void> _dialogoChiave([Map? esistente]) async {
    final nome = TextEditingController(text: esistente?['nome'] as String? ?? '');
    final note = TextEditingController(text: esistente?['note'] as String? ?? '');
    DateTime? scadenza = esistente?['scadenza'] != null
        ? DateTime.fromMillisecondsSinceEpoch((esistente!['scadenza'] as num).toInt())
        : null;
    final risultato = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: kCarta,
          title: Text(esistente == null ? 'Nuova chiave' : 'Modifica chiave', style: const TextStyle(color: kOro)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: nome,
              enabled: esistente == null,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(labelText: 'Nome (es. RunPod, Anthropic...)'),
            ),
            TextField(
              controller: note,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(labelText: 'Note (facoltative)'),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Text(
                  scadenza == null ? 'Nessuna scadenza impostata' : 'Scade: ${_data(scadenza!.millisecondsSinceEpoch)}',
                  style: const TextStyle(color: Colors.white60, fontSize: 13),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final scelta = await showDatePicker(
                    context: ctx,
                    initialDate: scadenza ?? DateTime.now(),
                    firstDate: DateTime(2024),
                    lastDate: DateTime(2100),
                  );
                  if (scelta != null) setDialogState(() => scadenza = scelta);
                },
                child: const Text('Scegli data'),
              ),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salva')),
          ],
        ),
      ),
    );
    final salva = risultato == true && nome.text.trim().isNotEmpty;
    final corpo = salva
        ? {
            'azione': 'aggiungi',
            if (esistente != null) 'id': esistente['id'],
            'nome': nome.text.trim(),
            if (scadenza != null) 'scadenza': scadenza!.millisecondsSinceEpoch,
            'note': note.text.trim(),
          }
        : null;
    nome.dispose();
    note.dispose();
    if (corpo != null) await _azioneChiave(corpo);
  }

  Widget _chiaveRiga(Map c) {
    final scadenzaMs = c['scadenza'] as num?;
    final ora = DateTime.now().millisecondsSinceEpoch;
    final scaduta = scadenzaMs != null && scadenzaMs.toInt() < ora;
    final inScadenza = scadenzaMs != null && !scaduta && scadenzaMs.toInt() - ora < 14 * 24 * 60 * 60 * 1000;
    final colore = scaduta ? Colors.redAccent : (inScadenza ? Colors.orangeAccent : Colors.white70);
    final note = (c['note'] as String?) ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(
              (c['nome'] as String?) ?? '—',
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, size: 18, color: Colors.white38),
            color: kCarta,
            onSelected: (v) {
              if (v == 'ruotata') _azioneChiave({'azione': 'ruotata', 'id': c['id']});
              if (v == 'modifica') _dialogoChiave(c);
              if (v == 'togli') _azioneChiave({'azione': 'togli', 'id': c['id']});
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'ruotata', child: Text('Segna come ruotata oggi')),
              PopupMenuItem(value: 'modifica', child: Text('Modifica')),
              PopupMenuItem(value: 'togli', child: Text('Rimuovi')),
            ],
          ),
        ]),
        Text(
          'Creata: ${_data(c['creata'])}${scadenzaMs != null ? ' · Scade: ${_data(scadenzaMs)}' : ''}',
          style: TextStyle(color: colore, fontSize: 12),
        ),
        if (note.isNotEmpty) Text(note, style: const TextStyle(color: Colors.white38, fontSize: 12)),
      ]),
    );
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

  Widget _titolo(String t, {Widget? extra}) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Row(children: [
          Text(t, style: const TextStyle(color: kOro, fontWeight: FontWeight.w700, fontSize: 15)),
          if (extra != null) ...[const SizedBox(width: 8), extra],
        ]),
      );

  /// Pallino colorato per lo stato del pod in tempo reale: verde acceso,
  /// arancione in avvio/riavvio, grigio spento, rosso se sconosciuto/irraggiungibile.
  Color _coloreStato(String? stato) {
    if (stato == 'RUNNING') return Colors.greenAccent;
    if (const {'RESTARTING', 'PENDING', 'CREATED'}.contains(stato)) return Colors.orangeAccent;
    if (const {'EXITED', 'TERMINATED', 'STOPPED'}.contains(stato)) return Colors.white38;
    return Colors.redAccent;
  }

  Widget _pallino(Color c) => Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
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
    final sicurezza = d?['sicurezza'] as Map<String, dynamic>?;
    final chiavi = (d?['chiavi'] as List?) ?? const [];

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
                _titolo('Pod', extra: _pallino(_coloreStato(macchina?['stato'] as String?))),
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
                _titolo('Sicurezza'),
                _riga('Redazioni nome creatore', '${sicurezza?['nomeRedattoTotale'] ?? 0}'),
                _riga('Ultima redazione', _data(sicurezza?['nomeRedattoData'])),
                Row(children: [
                  const Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('Chiavi API', style: TextStyle(color: kOro, fontWeight: FontWeight.w700, fontSize: 15)),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _dialogoChiave(),
                    icon: const Icon(Icons.add_circle_outline, color: Colors.white60),
                    tooltip: 'Aggiungi chiave',
                  ),
                ]),
                if (chiavi.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Text('Nessuna chiave registrata ancora.', style: TextStyle(color: Colors.white60, fontSize: 13)),
                  ),
                for (final c in chiavi.whereType<Map>()) _chiaveRiga(c),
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
