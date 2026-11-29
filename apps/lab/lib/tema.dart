import 'package:flutter/material.dart';

/// Colori e tema di Aehtra, in un solo posto.
const kSfondo = Color(0xFF0D1020);
const kCarta = Color(0xFF161233);
const kBarra = Color(0xFF1A1540);
const kViola = Color(0xFF9B7BFF);
const kOro = Color(0xFFE9CF93);
const kMiaBolla = Color(0xFF3B2F86);

final temaAehtra = ThemeData(
  brightness: Brightness.dark,
  scaffoldBackgroundColor: kSfondo,
  colorScheme: const ColorScheme.dark(primary: kViola, secondary: kOro),
  useMaterial3: true,
  fontFamilyFallback: const ['NotoColorEmoji'],
);

/// Immagini (segnaposto ritagliati dal collage di ChatGPT, da sostituire).
const kImgSfondo = 'assets/grafica/sfondo.jpg';
const kImgAehtraViso = 'assets/grafica/aehtra_viso.png';
String kImgPersonaggio(String nome, String posa) => 'assets/grafica/personaggi/${nome}_$posa.png';
