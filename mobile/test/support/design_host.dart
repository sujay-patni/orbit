import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/format/orbit_format.dart';
import 'package:orbit/core/theme/theme.dart';

/// A themed app with a base-currency format scope, at a fixed phone size and text scale.
Widget designHost(
  Widget home, {
  Brightness brightness = Brightness.dark,
  double textScale = 1,
  String currency = 'EUR',
}) => MaterialApp(
  theme: orbitTheme(brightness: brightness),
  debugShowCheckedModeBanner: false,
  // Like the app: the format scope sits above the navigator, so sheets and dialogs see it too.
  builder: (context, child) => OrbitFormat.forCurrency(
    baseCurrency: currency,
    child: MediaQuery.withClampedTextScaling(minScaleFactor: textScale, maxScaleFactor: textScale, child: child!),
  ),
  home: home,
);
