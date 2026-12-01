import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:aehtra_core/aehtra_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../main.dart' show aehtraGlobale;
import '../servizi/avvio.dart';
import '../servizi/lettore_file.dart';
import '../servizi/voce.dart';
import '../tema.dart';
import 'account.dart';
import 'admin.dart';
import 'bolla.dart';
import 'collegamento.dart';
import 'piano.dart';
import 'pod.dart';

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
  String? _statoModello;
  // Voce (30/11/2026): Aehtra legge le risposte ad alta voce; col microfono
  // le si parla. L'interruttore resta salvato sul telefono.
  Lettore? _lettore;
  bool _voceAttiva = true;
  bool _ascolto = false;
  bool _conversazione = false; // conversazione a voce continua (microfono)
  String _dettato = '';
  // Admin solo se il server lo conferma (sessione Google sascau1607@gmail.com):
  // finché non risponde, pannello admin e tasto del pod restano nascosti.
  bool _adminVerificato = false;
  // Tema: bianco di giorno, scuro la sera (si ricontrolla ogni minuto).
  bool _chiaro = diGiorno();
  Timer? _orologio;
  Tinte get _t => Tinte(_chiaro);

  static const _sug = [
    'Cos\'è una variabile in programmazione?',
    'Come funziona internet?',
    'Inventa un enigma su una parola a sorpresa',
    'Che cos\'è una rete neurale?',
    'Chi sei?',
  ];

  @override
  void initState() {
    super.initState();
    _msgs.add(Msg(false,
        'Sono Aethra. Scrivimi qui sotto.'));
    _orologio = Timer.periodic(const Duration(minutes: 1), (_) {
      final c = diGiorno();
      if (c != _chiaro && mounted) setState(() => _chiaro = c);
    });
    _avvia();
  }

  @override
  void dispose() {
    _timerPezzo?.cancel();
    _orologio?.cancel();
    Dettatura.ferma();
    _lettore?.chiudi();
    _ctl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _avvia() async {
    final a = await avviaAehtra();
    aehtraGlobale = a;
    if (!mounted) return;
    setState(() {
      _aehtra = a;
      // La voce parte spenta: parla solo se chi usa l'app la accende.
      _voceAttiva = a.archivio.leggi('voce-attiva') == '1';
      _lettore = Lettore(a.modello)..onCambio = () { if (mounted) setState(() {}); };
    });
    _controllaModello();
    _verificaAdmin();
    a.feedback.invia();
    a.aggiornaFile().then((n) {
      if (n > 0 && mounted) setState(() => _aggiornati += n);
    });
  }

  /// Chiede al server se chi usa l'app è l'admin. Se il server dice di no, la
  /// chiave admin salvata sul telefono si cancella: pannello e pod spariscono.
  Future<void> _verificaAdmin() async {
    final a = _aehtra;
    if (a == null) return;
    final p = await a.modello.piano();
    if (p == null) return; // server non raggiungibile: restano nascosti
    final admin = p['admin'] == true && (a.archivio.leggi('pod-chiave-admin') ?? '').isNotEmpty;
    if (p['admin'] != true && (a.archivio.leggi('pod-chiave-admin') ?? '').isNotEmpty) {
      await a.archivio.scrivi('pod-chiave-admin', '');
    }
    if (mounted) setState(() => _adminVerificato = admin);
  }

  Future<void> _apriPiano() async {
    final a = _aehtra;
    if (a == null) return;
    await apriPiano(context, a);
  }

  Future<void> _controllaModello() async {
    final a = _aehtra;
    if (a == null) return;
    setState(() => _statoModello = 'Mi collego…');
    try {
      await a.modello.prova();
      if (mounted) setState(() => _statoModello = 'Accesa');
    } catch (e) {
      final spenta = e is String && e.contains('spenta');
      if (mounted) setState(() => _statoModello = spenta ? 'Spenta · rispondo da sola' : 'Non raggiungibile · tocca qui');
    }
  }

  Future<void> _apriCollegamento() async {
    final a = _aehtra;
    if (a == null) return;
    await apriCollegamento(context, a.modello);
    if (mounted) _controllaModello();
  }

  Future<void> _apriPod() async {
    final a = _aehtra;
    if (a == null) return;
    await apriPod(context, a);
  }

  Future<void> _apriAccount() async {
    final a = _aehtra;
    if (a == null) return;
    final cambiato = await apriAccount(context, a);
    if (mounted && cambiato == true) {
      setState(() => _adminVerificato = false);
      await _verificaAdmin();
    }
  }

  Future<void> _apriAdmin() async {
    final a = _aehtra;
    if (a == null) return;
    await apriAdmin(context, a);
  }

  /// Tieni premuta una risposta: dici ad Aehtra se era giusta o la correggi.
  Future<void> _valuta(Msg x) async {
    final a = _aehtra;
    if (a == null || x.domanda == null) return;
    HapticFeedback.mediumImpact();
    final scelta = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: kCarta,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.check_circle_outline, color: kOro),
            title: const Text('È giusta'),
            subtitle: const Text('Aethra la impara alla prossima accensione'),
            onTap: () => Navigator.pop(c, 'giusta'),
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined, color: kViola),
            title: const Text('Correggi'),
            subtitle: const Text('Scrivi tu la risposta giusta'),
            onTap: () => Navigator.pop(c, 'correggi'),
          ),
        ]),
      ),
    );
    if (!mounted || scelta == null) return;
    if (scelta == 'giusta') {
      await a.conferma(x.domanda!, x.testo);
      _avviso('Segnata come giusta 👍');
      return;
    }
    final ctl = TextEditingController();
    final giusta = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: kCarta,
        title: const Text('Risposta giusta'),
        content: TextField(controller: ctl, autofocus: true, maxLines: 5, minLines: 2,
            decoration: InputDecoration(hintText: 'Come avrebbe dovuto rispondere?', filled: true, fillColor: kBarra,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: const Text('Insegna')),
        ],
      ),
    );
    ctl.dispose();
    if (!mounted || giusta == null || giusta.isEmpty) return;
    await a.correggi(x.domanda!, x.testo, giusta);
    _avviso('Imparato: la prossima volta risponde così');
  }

  void _avviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t), backgroundColor: kBarra));
  }

  int _silenzi = 0;
  bool _giuInAttesa = false;
  void _giu({bool anima = true}) {
    // un solo salto per fotogramma: prima ogni pezzo dello streaming
    // lanciava una nuova animazione e il telefono si scaldava (1/12/2026)
    if (_giuInAttesa) return;
    _giuInAttesa = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _giuInAttesa = false;
      if (!_scroll.hasClients) return;
      final fine = _scroll.position.maxScrollExtent;
      if (anima) {
        _scroll.animateTo(fine, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      } else {
        _scroll.jumpTo(fine);
      }
    });
  }

  // Streaming a scatti di ~100 ms invece che a ogni pezzo: stessa sensazione,
  // molti meno ridisegni dello schermo.
  Timer? _timerPezzo;
  String? _pezzoInAttesa;
  void _mostraPezzo() {
    _timerPezzo = null;
    final finora = _pezzoInAttesa;
    if (finora == null || !mounted) return;
    setState(() {
      final i = _msgs.lastIndexWhere((x) => x.pensa || x.inDiretta);
      final m = Msg(false, finora, inDiretta: true);
      if (i >= 0) {
        _msgs[i] = m;
      } else {
        _msgs.add(m);
      }
    });
    _giu(anima: false);
  }

  // Foto scelta col tasto 📎, in attesa di partire con il prossimo messaggio.
  Uint8List? _fotoInAttesa;

  Future<void> _invia([String? testo]) async {
    final foto = _fotoInAttesa;
    var q = (testo ?? _ctl.text).trim();
    if (q.isEmpty && foto != null) q = 'Cosa vedi in questa foto?';
    final a = _aehtra;
    if (q.isEmpty || a == null || _occupata) return;
    _fotoInAttesa = null;
    await _lettore?.ferma();
    if (_ascolto) await _fermaAscolto(invia: false);
    HapticFeedback.lightImpact();
    _ctl.clear();
    setState(() {
      _mostraSug = false;
      _occupata = true;
      _msgs.add(Msg(true, q, foto: foto));
      _msgs.add(Msg(false, foto != null ? 'Aethra sta guardando la foto…' : 'Aethra sta pensando…', pensa: true));
    });
    _giu();
    // Parla solo se chi usa l'app l'ha chiesto: altoparlante acceso o
    // conversazione a voce in corso.
    final parla = (_voceAttiva || _conversazione) && a.modello.voceDisponibile;
    if (parla) await _lettore?.inizia();
    // Streaming: la bolla si riempie mentre Aehtra scrive, e la voce legge
    // ogni frase appena è conclusa.
    final r = await a.rispondi(q, foto: foto != null ? 'data:image/jpeg;base64,${base64Encode(foto)}' : null, onPezzo: (finora) {
      if (!mounted) return;
      _pezzoInAttesa = finora;
      _timerPezzo ??= Timer(const Duration(milliseconds: 100), _mostraPezzo);
      if (parla) _lettore?.aggiungi(finora);
    });
    _timerPezzo?.cancel();
    _timerPezzo = null;
    _pezzoInAttesa = null;
    if (r.fonte == Fonte.modello) {
      HapticFeedback.selectionClick();
      _statoModello = 'Accesa';
    }
    if (!mounted) return;
    setState(() {
      _msgs.removeWhere((x) => x.pensa || x.inDiretta);
      _msgs.add(Msg.daRisposta(r, q));
      _occupata = false;
    });
    _giu();
    String? errore;
    if (parla && r.fonte == Fonte.modello) {
      errore = await _lettore?.concludi(r.testo);
    } else if (parla) {
      await _lettore?.ferma();
    }
    // Errori della voce: nessun avviso (la voce può essere spenta sul pod);
    // se riprova a parlare ci pensa il prossimo controllo di salute.
    if (errore != null) a.modello.voceDisponibile = false;
    // Conversazione a voce: finito di parlare, torna ad ascoltare.
    if (_conversazione && mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (_conversazione && mounted && !_occupata) _ascolta();
    }
  }

  Future<void> _cambiaVoce() async {
    final a = _aehtra;
    if (a == null) return;
    setState(() => _voceAttiva = !_voceAttiva);
    if (!_voceAttiva) _lettore?.ferma();
    await a.archivio.scrivi('voce-attiva', _voceAttiva ? '1' : '0');
  }

  /// Il microfono accende e spegne la conversazione a voce: finché è attiva,
  /// Aehtra ti ascolta, risponde a voce e poi torna ad ascoltarti.
  Future<void> _microfono() async {
    if (_conversazione) {
      setState(() => _conversazione = false);
      await _fermaAscolto(invia: false);
      await _lettore?.ferma();
      return;
    }
    if (!await Dettatura.prepara()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Per parlare con Aethra consenti microfono e riconoscimento vocale in Impostazioni › Aethra.')));
      return;
    }
    HapticFeedback.mediumImpact();
    await _lettore?.ferma();
    setState(() => _conversazione = true);
    if (!_occupata) _ascolta();
  }

  Future<void> _ascolta() async {
    if (!_conversazione || _ascolto || !mounted) return;
    setState(() {
      _ascolto = true;
      _dettato = '';
    });
    await Dettatura.avvia((testo, finito) {
      if (!mounted || !_ascolto) return;
      setState(() {
        _dettato = testo;
        _ctl.text = testo;
      });
      if (finito) _fermaAscolto(invia: true);
    });
  }

  Future<void> _fermaAscolto({required bool invia}) async {
    if (!_ascolto) return;
    await Dettatura.ferma();
    final testo = _dettato.trim();
    if (!mounted) return;
    setState(() => _ascolto = false);
    if (invia && testo.isNotEmpty) {
      _silenzi = 0;
      await _invia(testo);
    } else if (invia && _conversazione) {
      // silenzio: si riascolta, ma dopo 3 silenzi di fila la conversazione
      // si chiude da sola: il microfono sempre acceso scaldava il telefono
      _silenzi++;
      if (_silenzi >= 3) {
        setState(() => _conversazione = false);
        _silenzi = 0;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Conversazione a voce in pausa: nessuno parlava. Tocca il microfono per riprendere.')));
        }
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      _ascolta();
    }
  }

  /// True solo per Andrei: la chiave admin arriva soltanto accedendo con
  /// l'account Google sascau1607@gmail.com (vedi account.dart). A chiunque
  /// altro pannello admin, accensione del pod e comandi rapidi non compaiono.
  bool get _admin => _adminVerificato && (_aehtra?.archivio.leggi('pod-chiave-admin') ?? '').isNotEmpty;

  Color get _coloreStato {
    final s = _statoModello ?? '';
    if (s == 'Accesa') return const Color(0xFF4ADE80);
    if (s.startsWith('Spenta')) return Colors.white38;
    if (s.startsWith('Mi collego')) return kOro;
    return Colors.orangeAccent;
  }

  @override
  Widget build(BuildContext context) {
    final m = _aehtra?.memoria;
    final t = _t;
    return Theme(
      data: _chiaro ? temaChiaro : temaAehtra,
      child: Scaffold(
      backgroundColor: t.sfondo,
      appBar: AppBar(
        backgroundColor: t.sfondo,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 18,
        title: GestureDetector(
          // Il collegamento manuale al modello è roba da admin.
          onTap: _admin ? _apriCollegamento : null,
          behavior: HitTestBehavior.opaque,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Aethra', style: TextStyle(color: t.testo, fontSize: 19, fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            Container(width: 7, height: 7, decoration: BoxDecoration(color: _coloreStato, shape: BoxShape.circle)),
            if (_admin && m != null) ...[
              const SizedBox(width: 8),
              Text('${_statoModello ?? ''}${_aggiornati > 0 ? ' · $_aggiornati file aggiornati' : ''}',
                  style: TextStyle(fontSize: 12, color: t.testo3)),
            ],
          ]),
        ),
        actions: [
          if ((_lettore?.parlando ?? false))
            IconButton(
              icon: Icon(Icons.stop_circle_outlined, color: t.testo2),
              tooltip: 'Zittisci',
              onPressed: () => _lettore?.ferma(),
            ),
          if (_admin)
            IconButton(
              icon: Icon(Icons.power_settings_new, color: t.testo2),
              tooltip: 'Pod',
              onPressed: _apriPod,
            ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_horiz, color: t.testo2),
            color: t.barra,
            onSelected: (v) {
              if (v == 'account') _apriAccount();
              if (v == 'piano') _apriPiano();
              if (v == 'voce') _cambiaVoce();
              if (v == 'admin') _apriAdmin();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'account',
                child: Text((_aehtra?.modello.nomeUtente.isNotEmpty ?? false) ? 'Account · ${_aehtra!.modello.nomeUtente}' : 'Accedi'),
              ),
              const PopupMenuItem(value: 'piano', child: Text('Il tuo piano')),
              if (_aehtra?.modello.voceDisponibile ?? false)
                PopupMenuItem(value: 'voce', child: Text(_voceAttiva ? 'Disattiva la voce' : 'Attiva la voce')),
              if (_admin) const PopupMenuItem(value: 'admin', child: Text('Pannello admin')),
            ],
          ),
        ],
      ),
      // SafeArea solo in alto: la barra di scrittura gestisce da sola il bordo
      // basso (colore pieno fino in fondo, niente striscia di sfondo sotto).
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          if (_aehtra != null) _SondaggioBanner(aehtra: _aehtra!),
          Expanded(
            child: RepaintBoundary(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
                itemCount: _msgs.length + (_mostraSug ? 1 : 0),
                itemBuilder: (context, i) {
                  if (i < _msgs.length) {
                    final x = _msgs[i];
                    return Bolla(x, onTieniPremuto: x.domanda == null ? null : () => _valuta(x));
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final s in _sug)
                        ActionChip(
                          label: Text(s, style: TextStyle(fontSize: 13.5, color: t.testo2)),
                          backgroundColor: Colors.transparent,
                          side: BorderSide(color: t.bordo),
                          shape: const StadiumBorder(),
                          onPressed: () => _invia(s),
                        ),
                    ]),
                  );
                },
              ),
            ),
          ),
          if (_admin) _pulsantiAdmin(),
          if (_fotoInAttesa != null) _anteprimaFoto(),
          _barraScrittura(),
        ]),
      ),
      ),
    );
  }

  // Pulsanti rapidi solo per l'admin (1/12/2026): mandano un comando già scritto.
  static const _comandiRapidi = <(String, String)>[
    ('Enigmi oggi', 'Quanti enigmi hai creato oggi, divisi per tema?'),
    ('Riepilogo', 'Fammi il riepilogo di oggi: enigmi, chat e feedback.'),
    ('Da approvare', 'Quanti feedback sono da approvare?'),
    ('Pausa enigmi', 'Metti in pausa gli enigmi.'),
    ('Riprendi enigmi', 'Riprendi gli enigmi.'),
    ('Riaddestra', 'Avvia il riaddestramento ora.'),
    ('Comandi', 'Che comandi hai?'),
  ];

  Widget _pulsantiAdmin() => Container(
        color: _t.sfondo,
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          children: [
            for (final (etichetta, testo) in _comandiRapidi)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  label: Text(etichetta, style: TextStyle(fontSize: 12, color: _t.testo2)),
                  backgroundColor: Colors.transparent,
                  side: BorderSide(color: _t.bordo),
                  visualDensity: VisualDensity.compact,
                  onPressed: _occupata ? null : () => _invia(testo),
                ),
              ),
          ],
        ),
      );

  // Tasto 📎 (1/12/2026): foto (fotocamera o galleria) o file da far leggere ad Aehtra.
  Widget _menuAllega() => PopupMenuButton<String>(
        tooltip: 'Allega',
        icon: Icon(Icons.add, color: _fotoInAttesa != null ? kOro : _t.testo2),
        color: _t.barra,
        enabled: !_occupata,
        onSelected: (v) async {
          if (v == 'web') {
            await _aehtra?.archivio.scrivi('ricerca-web', _ricercaWeb ? '0' : '1');
            if (mounted) setState(() {});
          } else if (v == 'file') {
            _scegliFile();
          } else {
            _scegliFoto(v == 'fotocamera' ? ImageSource.camera : ImageSource.gallery);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'fotocamera', child: Text('Scatta una foto')),
          const PopupMenuItem(value: 'galleria', child: Text('Foto dalla galleria')),
          const PopupMenuItem(value: 'file', child: Text('File (PDF, Word, Excel, CSV, testo)')),
          const PopupMenuDivider(),
          CheckedPopupMenuItem(value: 'web', checked: _ricercaWeb, child: const Text('Ricerca web')),
        ],
      );

  Future<void> _scegliFoto(ImageSource origine) async {
    try {
      final x = await ImagePicker().pickImage(source: origine, maxWidth: 1280, maxHeight: 1280, imageQuality: 75);
      if (x == null) return;
      final dati = await x.readAsBytes();
      if (!mounted) return;
      setState(() => _fotoInAttesa = dati); // si vede l'anteprima: nessun avviso in basso
    } catch (_) {
      _avviso('Non riesco ad aprire le foto: controlla i permessi dell\'app.');
    }
  }

  Future<void> _scegliFile() async {
    final a = _aehtra;
    if (a == null) return;
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: LettoreFile.estensioni, withData: true);
      final f = r?.files.single;
      if (f == null || f.bytes == null) return;
      if (f.size > 15 * 1024 * 1024) {
        _avviso('File troppo grande (massimo 15 MB).');
        return;
      }
      setState(() {
        _occupata = true;
        _msgs.add(Msg(true, '📎 ${f.name}'));
        _msgs.add(Msg(false, 'Aethra sta leggendo il file…', pensa: true));
      });
      _giu();
      final testo = LettoreFile.leggi(f.name, f.bytes!);
      final esito = await a.modello.mandaFile(f.name, testo);
      if (!mounted) return;
      setState(() {
        _msgs.removeWhere((x) => x.pensa);
        _msgs.add(Msg(false, esito));
        _occupata = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _msgs.removeWhere((x) => x.pensa);
        _msgs.add(Msg(false, e is String ? e : 'Non sono riuscita a leggere il file.'));
        _occupata = false;
      });
    }
    _giu();
  }

  Widget _anteprimaFoto() => Container(
        color: _t.sfondo,
        padding: const EdgeInsets.fromLTRB(18, 6, 12, 0),
        alignment: Alignment.centerLeft,
        child: Stack(children: [
          ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(_fotoInAttesa!, height: 70, cacheHeight: 140)),
          Positioned(
            right: 0,
            top: 0,
            child: GestureDetector(
              onTap: () => setState(() => _fotoInAttesa = null),
              child: const CircleAvatar(radius: 11, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 14, color: Colors.white)),
            ),
          ),
        ]),
      );

  bool get _ricercaWeb => (_aehtra?.archivio.leggi('ricerca-web') ?? '1') != '0';

  Widget _barraScrittura() => Container(
        color: _t.sfondo,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Container(
              decoration: BoxDecoration(color: _t.barra, borderRadius: BorderRadius.circular(26)),
              padding: const EdgeInsets.fromLTRB(2, 2, 6, 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                _menuAllega(),
                Expanded(
                  child: TextField(
                    controller: _ctl,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.newline,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    style: TextStyle(fontSize: 16, color: _t.testo),
                    decoration: InputDecoration(
                      hintText: _ascolto ? 'Ti ascolto…' : (_conversazione ? 'Conversazione a voce…' : 'Scrivi ad Aethra'),
                      hintStyle: TextStyle(color: _t.testo3),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 13),
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(_conversazione ? Icons.mic : Icons.mic_none,
                      color: _conversazione ? (_ascolto ? Colors.redAccent : const Color(0xFFFF8A9A)) : _t.testo2),
                  tooltip: _conversazione ? 'Conversazione a voce attiva: tocca per terminare' : 'Parla con Aethra',
                  onPressed: _microfono,
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4, left: 2),
                  child: SizedBox(
                    width: 38,
                    height: 38,
                    child: IconButton.filled(
                      padding: EdgeInsets.zero,
                      style: IconButton.styleFrom(
                        backgroundColor: _t.invio,
                        disabledBackgroundColor: _t.bordo,
                      ),
                      icon: Icon(Icons.arrow_upward_rounded, size: 22, color: _t.invioIcona),
                      onPressed: _occupata ? null : () => _invia(),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
}

/// Sondaggio rapido (idea pannello admin "sondaggio rapido agli utenti"):
/// se l'admin ne ha aperto uno, compare qui sopra la chat finché non si
/// vota (poi resta nascosto su questo telefono, vedi _votatoKey).
class _SondaggioBanner extends StatefulWidget {
  final Aehtra aehtra;
  const _SondaggioBanner({required this.aehtra});
  @override
  State<_SondaggioBanner> createState() => _SondaggioBannerState();
}

class _SondaggioBannerState extends State<_SondaggioBanner> {
  final _http = http.Client();
  Map<String, dynamic>? _sondaggio;
  bool _votato = false;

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

  String _votatoKey(int id) => 'sondaggio-votato-$id';

  Future<void> _carica() async {
    try {
      final base = widget.aehtra.modello.serverBase;
      final r = await _http.get(Uri.parse('$base/api/aehtra/sondaggio-attivo')).timeout(const Duration(seconds: 10));
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final s = j['sondaggio'] as Map<String, dynamic>?;
      if (!mounted || s == null) return;
      final id = (s['id'] as num).toInt();
      setState(() {
        _sondaggio = s;
        _votato = widget.aehtra.archivio.leggi(_votatoKey(id)) == '1';
      });
    } catch (_) {
      // niente di grave: il banner resta semplicemente invisibile
    }
  }

  Future<void> _vota(int opzione) async {
    final s = _sondaggio;
    if (s == null) return;
    final id = (s['id'] as num).toInt();
    try {
      final base = widget.aehtra.modello.serverBase;
      await _http
          .post(
            Uri.parse('$base/api/aehtra/sondaggio-vota'),
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({'dispositivo': widget.aehtra.feedback.dispositivo, 'opzione': opzione}),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
    await widget.aehtra.archivio.scrivi(_votatoKey(id), '1');
    if (mounted) setState(() => _votato = true);
  }

  @override
  Widget build(BuildContext context) {
    final s = _sondaggio;
    if (s == null || _votato) return const SizedBox.shrink();
    final opzioni = (s['opzioni'] as List?) ?? const [];
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Tinte.di(context).barra, borderRadius: BorderRadius.circular(14), border: Border.all(color: kViola)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s['domanda'] as String? ?? '', style: TextStyle(color: Tinte.di(context).testo, fontWeight: FontWeight.w700, fontSize: 13)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (int i = 0; i < opzioni.length; i++)
              OutlinedButton(
                onPressed: () => _vota(i),
                child: Text(opzioni[i] as String, style: const TextStyle(fontSize: 12)),
              ),
          ],
        ),
      ]),
    );
  }
}
