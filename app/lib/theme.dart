import 'package:flutter/material.dart';

/// BoardVerse black + lime arcade theme (matches the approved prototype).
const lime = Color(0xFFB4FF39);
const panel = Color(0xFF101408);
const panel2 = Color(0xFF171D0B);
const borderColor = Color(0xFF2A3318);
const muted = Color(0xFF9AA58A);

ThemeData boardverseTheme() {
  const scheme = ColorScheme.dark(
    primary: lime,
    onPrimary: Colors.black,
    secondary: lime,
    surface: panel,
    onSurface: Color(0xFFF4F7EC),
    error: Color(0xFFFF5D5D),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.black,
    cardTheme: CardThemeData(
      color: panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: borderColor),
      ),
      margin: const EdgeInsets.only(bottom: 14),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF0A0D05),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: borderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: lime),
      ),
      labelStyle: const TextStyle(color: muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: lime,
        foregroundColor: Colors.black,
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFFF4F7EC),
        side: const BorderSide(color: borderColor),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.black,
      indicatorColor: lime,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.selected) ? lime : muted,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? Colors.black
              : muted,
        ),
      ),
    ),
  );
}

Color hexColor(String hex) {
  final cleaned = hex.replaceAll('#', '');
  if (cleaned.length != 6) return lime;
  return Color(int.parse('FF$cleaned', radix: 16));
}

Widget avatar(String displayName, String colorHex, {double radius = 19}) {
  final initial =
      displayName.trim().isEmpty ? '?' : displayName.trim()[0].toUpperCase();
  return CircleAvatar(
    radius: radius,
    backgroundColor: hexColor(colorHex),
    child: Text(initial,
        style: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.w900,
            fontSize: radius * 0.85)),
  );
}

const seatColors = [
  Color(0xFFFF4747), // red
  Color(0xFFFFD23F), // yellow
  Color(0xFF4DC9FF), // blue
  Color(0xFF7CFF6B), // green
];
