import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/servizi/documenti_chat.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

String parte(DocumentoGenerato doc, String nome) {
  final z = ZipDecoder().decodeBytes(doc.byte, verify: true);
  return utf8.decode(z.findFile(nome)!.content as List<int>);
}

void main() {
  test('Distingue richieste di creazione da domande normali', () {
    expect(FormatoDocumento.richiesto('Creami un Excel con gli incassi'), FormatoDocumento.excel);
    expect(FormatoDocumento.richiesto('/xlsx inventario'), FormatoDocumento.excel);
    expect(FormatoDocumento.richiesto('genera un PDF'), FormatoDocumento.pdf);
    expect(FormatoDocumento.richiesto('/docx relazione'), FormatoDocumento.word);
    expect(FormatoDocumento.richiesto('Come si fa un PDF?'), isNull);
    expect(FormatoDocumento.richiesto('Leggi questo PDF'), isNull);
  });

  test('Rifiuta payload non validi e accetta una richiesta di chiarimento', () async {
    expect(() => DocumentiChat.leggi('testo prima del JSON {}'), throwsFormatException);
    expect(DocumentiChat.chiarimento(DocumentiChat.leggi('{"chiarimento":"Quali dati?"}')), 'Quali dati?');
    await expectLater(DocumentiChat.genera(FormatoDocumento.excel, {'titolo': 'Test', 'righe': [[{'url':'x'}]]}), throwsFormatException);
    await expectLater(DocumentiChat.apri('../mio-file.pdf'), throwsFormatException);
  });

  test('CSV con BOM, escaping, zero e difesa contro formule nel testo', () async {
    final doc = await DocumentiChat.genera(FormatoDocumento.csv, {
      'titolo': '../Incassi', 'righe': [['Prodotto; "A"', '=1+2', 0, null]]
    });
    final t = utf8.decode(doc.byte);
    expect(doc.nome, 'Incassi.csv');
    expect(doc.byte.take(3), orderedEquals([239, 187, 191]));
    expect(t, contains('"Prodotto; ""A""";"\'=1+2";"0";""'));
  });

  test('Excel genera un workbook, numeri reali e stringhe senza formule', () async {
    final doc = await DocumentiChat.genera(FormatoDocumento.excel, {
      'titolo': 'Incassi', 'righe': [['A & B', 0, '=1+2']]
    });
    expect(doc.nome, 'Incassi.xlsx');
    final sheet = parte(doc, 'xl/worksheets/sheet1.xml');
    expect(parte(doc, 'xl/workbook.xml'), contains('r:id="rId1"'));
    expect(sheet, contains('<c r="B1"><v>0</v></c>'));
    expect(sheet, contains('A &amp; B'));
    expect(sheet, contains('>=1+2</t>'));
    expect(sheet, isNot(contains('<f>')));
  });

  test('Word comprime testo con caratteri XML e paragrafi', () async {
    final doc = await DocumentiChat.genera(FormatoDocumento.word, {
      'titolo': 'Report <test>', 'paragrafi': ['Primo & secondo', 'Riga\nA capo']
    });
    expect(doc.nome, 'Report_test.docx');
    final xml = parte(doc, 'word/document.xml');
    expect(xml, contains('Report &lt;test&gt;'));
    expect(xml, contains('Primo &amp; secondo'));
    expect(xml, contains('<w:br/>'));
  });

  test('PDF apribile e con contenuto di testo', () async {
    final file = await DocumentiChat.genera(FormatoDocumento.pdf, {
      'titolo': 'Rapporto', 'paragrafi': ['Incasso: 300 euro.', 'Giornata conclusa.']
    });
    expect(file.byte.take(4), orderedEquals(ascii.encode('%PDF')));
    final d = PdfDocument(inputBytes: file.byte);
    try {
      expect(d.pages.count, greaterThan(0));
      expect(PdfTextExtractor(d).extractText(), contains('300 euro'));
    } finally {
      d.dispose();
    }
  });

  test('Il riferimento locale resta nello storico, i vecchi messaggi restano leggibili', () {
    const m = MessaggioSalvato(false, 'A.csv', documento: 'abcdefabcdefabcdefabcdef/A.csv');
    expect(MessaggioSalvato.daJson(m.toJson()).documento, m.documento);
    expect(MessaggioSalvato.daJson({'io': true, 't':'ciao'}).documento, isNull);
  });
}
