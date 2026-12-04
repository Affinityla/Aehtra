import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/servizi/voce.dart';

void main() {
  test('La frase lunga con una virgola interna resta intera', () {
    const frase = 'Quando avrai finito il turno, fammi sapere come sono andati gli incassi di questa sera.';
    expect(Lettore.frasi(frase), [frase]);
    expect(Lettore.frasi(frase, primaCorta: true).length, 2);
  });
}
