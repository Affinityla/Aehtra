import 'dart:convert';

import 'package:aehtra_core/aehtra_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../tema.dart';

/// Pannello admin dell'app Aehtra Lab: visibile solo a chi ha la chiave admin
/// in archivio (arriva da sola accedendo con Google col tuo account, vedi
/// schermate/account.dart). Diviso in schede (Pod, Addestramento, Sicurezza,
/// Utenti) invece di un unico elenco lunghissimo, perché con tutte le voci
/// aggiunte nel tempo uno scroll solo era diventato confusionario.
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

class _AdminState extends State<_Admin> with SingleTickerProviderStateMixin {
  final _http = http.Client();
  late final TabController _tab;
  Map<String, dynamic>? _dati;
  List<dynamic> _feedback = const [];
  String? _errore;
  bool _carico = true;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 4, vsync: this);
    _carica();
  }

  @override
  void dispose() {
    _http.close();
    _tab.dispose();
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

  /// POST generico verso una rotta admin (protetta dalla chiave), con il
  /// corpo JSON facoltativo. Ricarica il pannello se va a buon fine, mostra
  /// un avviso in basso se no. Usato per tutte le azioni del pannello che
  /// scrivono qualcosa (chiavi, manutenzione, riaddestramento forzato...).
  Future<bool> _postAdmin(String percorso, [Map<String, dynamic>? corpo]) async {
    final chiave = widget.aehtra.archivio.leggi('pod-chiave-admin') ?? '';
    if (chiave.isEmpty) return false;
    try {
      final base = widget.aehtra.modello.serverBase;
      await _http
          .post(
            Uri.parse('$base$percorso?k=${Uri.encodeComponent(chiave)}'),
            headers: const {'content-type': 'application/json'},
            body: corpo != null ? jsonEncode(corpo) : null,
          )
          .timeout(const Duration(seconds: 15));
      return true;
    } catch (_) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Operazione non riuscita: controlla la connessione.')),
      );
      return false;
    }
  }

  /// Aggiunge/modifica/rimuove una voce del registro chiavi API (RunPod,
  /// Cloudflare, Anthropic, Gemini...). È solo un promemoria di quando sono
  /// state create o ruotate: non genera davvero nuove chiavi, va fatto a
  /// mano dalla console del fornitore (RunPod non offre un'API per crearle).
  Future<void> _azioneChiave(Map<String, dynamic> corpo) async {
    if (await _postAdmin('/api/aehtra/chiavi', corpo)) await _carica();
  }

  /// "Avvia riaddestramento ora": accende l'interruttore che il pod legge e
  /// consuma da solo nel suo ciclo (ogni 10 minuti), saltando l'attesa delle
  /// 2 ore e la soglia minima di esempi — ma solo se c'è almeno un esempio
  /// in coda, altrimenti non succede nulla al prossimo giro del pod.
  Future<void> _forzaRiaddestramento() async {
    final ok = await _postAdmin('/api/aehtra/forza-riaddestramento');
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fatto: Aehtra se ne accorgerà entro 10 minuti, al prossimo giro del pod.')),
      );
    }
  }

  /// Imposta o toglie il messaggio di manutenzione: mentre è impostato, chi
  /// scrive ad Aehtra in chat vede questo messaggio invece dell'errore
  /// secco, e il pod non viene svegliato automaticamente.
  Future<void> _salvaManutenzione(String messaggio) async {
    if (await _postAdmin('/api/aehtra/manutenzione', {'messaggio': messaggio})) await _carica();
  }

  Future<void> _dialogoManutenzione(String attuale) async {
    final testo = TextEditingController(text: attuale);
    final risultato = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kCarta,
        title: const Text('Messaggio di manutenzione', style: TextStyle(color: kOro)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: testo,
            maxLines: 3,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
              labelText: 'Testo (vuoto = funzionamento normale)',
              hintText: 'Es: Aehtra sta facendo manutenzione, torna tra poco!',
            ),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
          TextButton(onPressed: () => Navigator.pop(ctx, testo.text.trim()), child: const Text('Salva')),
        ],
      ),
    );
    testo.dispose();
    if (risultato != null) await _salvaManutenzione(risultato);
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

  /// Copia un riepilogo testuale del pannello negli appunti, per incollarlo
  /// rapidamente in chat quando serve aiuto su un problema.
  Future<void> _copiaTutto() async {
    final d = _dati;
    if (d == null) return;
    final addestramento = d['addestramento'] as Map<String, dynamic>?;
    final pod = d['pod'] as Map<String, dynamic>?;
    final macchina = d['macchina'] as Map<String, dynamic>?;
    final sicurezza = d['sicurezza'] as Map<String, dynamic>?;
    final account = (d['account'] as List?) ?? const [];
    final testo = StringBuffer()
      ..writeln('Pannello admin Aehtra — ${_data(DateTime.now().millisecondsSinceEpoch)}')
      ..writeln('Pod: ${macchina?['stato'] ?? '—'} · ultimo uso in chat: ${_data(pod?['ultimoUsoChat'])}')
      ..writeln(
          'Addestramento: ${addestramento?['riaddestramenti'] ?? 0} riaddestramenti (ultimo ${_data(addestramento?['riaddestramentoData'])}), ${addestramento?['correzioniNonIncorporate'] ?? 0} correzioni non ancora incorporate')
      ..writeln('Sicurezza: ${sicurezza?['nomeRedattoTotale'] ?? 0} redazioni del nome del creatore')
      ..writeln('Account registrati: ${account.length}');
    await Clipboard.setData(ClipboardData(text: testo.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Riepilogo copiato negli appunti.')));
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

  Widget _storicoRiga(Map s) {
    final accensione = s['tipo'] == 'accensione';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Icon(accensione ? Icons.power_settings_new : Icons.power_off, size: 14, color: accensione ? Colors.greenAccent : Colors.white38),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '${accensione ? "Accensione" : "Spegnimento"} · ${(s['motivo'] as String?) ?? ""}',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ),
        Text(_data(s['quando']), style: const TextStyle(color: Colors.white38, fontSize: 11)),
      ]),
    );
  }

  Widget _domandaRiga(Map q) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text((q['domanda'] as String?) ?? '', style: const TextStyle(color: Colors.white70, fontSize: 12))),
          Text('×${q['volte'] ?? 0}', style: const TextStyle(color: Colors.white38, fontSize: 11, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _accessoRiga(Map a) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          const Icon(Icons.login, size: 13, color: Colors.white38),
          const SizedBox(width: 6),
          Expanded(child: Text((a['dispositivo'] as String?) ?? '?', style: const TextStyle(color: Colors.white70, fontSize: 12))),
          Text(_data(a['quando']), style: const TextStyle(color: Colors.white38, fontSize: 11)),
        ]),
      );

  /// Quante nuove registrazioni (password + Google insieme) ci sono state
  /// per ciascuno degli ultimi 7 giorni, solo contando le date che gli
  /// account hanno davvero.
  List<MapEntry<DateTime, int>> _registrazioniPerGiorno(List account) {
    final oggi = DateTime.now();
    final giorni = List.generate(7, (i) => DateTime(oggi.year, oggi.month, oggi.day).subtract(Duration(days: 6 - i)));
    final conteggi = {for (final g in giorni) g: 0};
    for (final a in account.whereType<Map>()) {
      final creato = a['creato'] as num?;
      if (creato == null) continue;
      final d = DateTime.fromMillisecondsSinceEpoch(creato.toInt());
      final giorno = DateTime(d.year, d.month, d.day);
      if (conteggi.containsKey(giorno)) conteggi[giorno] = conteggi[giorno]! + 1;
    }
    return conteggi.entries.toList();
  }

  Widget _registrazioniGrafico(List account) {
    const giorni = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];
    return Row(children: [
      for (final e in _registrazioniPerGiorno(account))
        Expanded(
          child: Column(children: [
            Text('${e.value}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
            Text(giorni[e.key.weekday - 1], style: const TextStyle(color: Colors.white38, fontSize: 10)),
          ]),
        ),
    ]);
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
          Expanded(child: Text(t, style: const TextStyle(color: kOro, fontWeight: FontWeight.w700, fontSize: 15))),
          if (extra != null) extra,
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

  Widget _tabPod(Map<String, dynamic> d) {
    final pod = d['pod'] as Map<String, dynamic>?;
    final macchina = d['macchina'] as Map<String, dynamic>?;
    final storico = (d['storico'] as List?) ?? const [];
    final manutenzione = (d['manutenzione'] as String?) ?? '';
    // Se la voce più recente dello storico è un'accensione (e il pod risulta
    // ancora acceso ora), è acceso ininterrottamente da quel momento: se sono
    // già parecchie ore, vale la pena avvisare per non lasciarlo acceso a
    // vuoto senza accorgersene.
    Duration? accesoDa;
    if (storico.isNotEmpty && storico.first is Map && (storico.first as Map)['tipo'] == 'accensione' && macchina?['stato'] == 'RUNNING') {
      final quando = (storico.first as Map)['quando'] as num?;
      if (quando != null) accesoDa = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(quando.toInt()));
    }
    return ListView(children: [
      _titolo('Stato', extra: _pallino(_coloreStato(macchina?['stato'] as String?))),
      _riga('Macchina', (macchina?['stato'] as String?) ?? '—'),
      _riga('Ultimo uso in chat', _data(pod?['ultimoUsoChat'])),
      _riga('Ultimo avvio richiesto', _data(pod?['ultimoAvvioRichiesto'])),
      if (accesoDa != null && accesoDa.inHours >= 3)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '⚠️ Acceso ininterrottamente da ${accesoDa.inHours}h: controlla se serve ancora.',
            style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
          ),
        ),
      _titolo('Manutenzione'),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          onPressed: () => _dialogoManutenzione(manutenzione),
          child: Text(manutenzione.isEmpty ? 'Attiva manutenzione' : 'Modifica/disattiva', style: const TextStyle(fontSize: 12)),
        ),
      ),
      if (manutenzione.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('In manutenzione: "$manutenzione"', style: const TextStyle(color: Colors.orangeAccent, fontSize: 12)),
        ),
      if (storico.isNotEmpty) ...[
        _titolo('Storico accensioni/spegnimenti'),
        for (final s in storico.take(12).whereType<Map>()) _storicoRiga(s),
      ],
    ]);
  }

  Widget _tabAddestramento(Map<String, dynamic> d) {
    final addestramento = d['addestramento'] as Map<String, dynamic>?;
    final domande = (addestramento?['domandeFrequenti'] as List?) ?? const [];
    return ListView(children: [
      _titolo('Azioni dirette'),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          onPressed: _forzaRiaddestramento,
          child: const Text('Avvia riaddestramento ora', style: TextStyle(fontSize: 12)),
        ),
      ),
      _titolo('Statistiche'),
      _riga('Lezioni totali', '${addestramento?['lezioniTotali'] ?? 0}'),
      _riga('Insegnate da Andrei', '${addestramento?['insegnateDaAndrei'] ?? 0}'),
      _riga('Scambi in chat', '${addestramento?['chatEventi'] ?? 0}'),
      _riga('Enigmi dal gioco', '${addestramento?['giocoEnigmi'] ?? 0}'),
      _riga('Riaddestramenti (LoRA)', '${addestramento?['riaddestramenti'] ?? 0}'),
      _riga('Ultimo riaddestramento', _data(addestramento?['riaddestramentoData'])),
      _riga('Correzioni non ancora incorporate', '${addestramento?['correzioniNonIncorporate'] ?? 0}'),
      if (domande.isNotEmpty) ...[
        _titolo('Domande più frequenti'),
        for (final q in domande.whereType<Map>()) _domandaRiga(q),
      ],
    ]);
  }

  Widget _tabSicurezza(Map<String, dynamic> d) {
    final sicurezza = d['sicurezza'] as Map<String, dynamic>?;
    final chiavi = (d['chiavi'] as List?) ?? const [];
    final accessi = (d['accessiAdmin'] as List?) ?? const [];
    return ListView(children: [
      _titolo('Rete di sicurezza'),
      _riga('Redazioni nome creatore', '${sicurezza?['nomeRedattoTotale'] ?? 0}'),
      _riga('Ultima redazione', _data(sicurezza?['nomeRedattoData'])),
      _titolo(
        'Chiavi API',
        extra: IconButton(
          onPressed: () => _dialogoChiave(),
          icon: const Icon(Icons.add_circle_outline, color: Colors.white60, size: 20),
          tooltip: 'Aggiungi chiave',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
        ),
      ),
      if (chiavi.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 6),
          child: Text('Nessuna chiave registrata ancora.', style: TextStyle(color: Colors.white60, fontSize: 13)),
        ),
      for (final c in chiavi.whereType<Map>()) _chiaveRiga(c),
      if (accessi.isNotEmpty) ...[
        _titolo('Ultimi accessi al pannello'),
        for (final a in accessi.take(10).whereType<Map>()) _accessoRiga(a),
      ],
    ]);
  }

  Widget _tabUtenti(Map<String, dynamic> d) {
    final account = (d['account'] as List?) ?? const [];
    return ListView(children: [
      _titolo('Nuove registrazioni (ultimi 7 giorni)'),
      _registrazioniGrafico(account),
      _titolo('Account registrati (${account.length})'),
      if (account.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 6),
          child: Text('Nessuno si è ancora registrato.', style: TextStyle(color: Colors.white60, fontSize: 13)),
        ),
      for (final a in account.whereType<Map>())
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
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final d = _dati;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.85,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Expanded(
              child: Text('Pannello admin', style: TextStyle(color: kOro, fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            IconButton(
              onPressed: d == null ? null : _copiaTutto,
              icon: const Icon(Icons.copy_all, color: Colors.white60),
              tooltip: 'Copia tutto',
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
          if (d != null) ...[
            TabBar(
              controller: _tab,
              isScrollable: true,
              labelColor: kOro,
              unselectedLabelColor: Colors.white60,
              indicatorColor: kOro,
              tabs: const [
                Tab(text: 'Pod'),
                Tab(text: 'Addestramento'),
                Tab(text: 'Sicurezza'),
                Tab(text: 'Utenti'),
              ],
            ),
            Expanded(
              child: TabBarView(controller: _tab, children: [
                _tabPod(d),
                _tabAddestramento(d),
                _tabSicurezza(d),
                _tabUtenti(d),
              ]),
            ),
          ],
          const SizedBox(height: 6),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Chiudi')),
        ]),
      ),
    );
  }
}
