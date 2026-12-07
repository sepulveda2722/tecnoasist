// TecnoAsist (TecnoPC-CS): colores y piezas del estilo propio de la pantalla principal.
import 'package:flutter/material.dart';

class TaColors {
  TaColors._();

  static const String display = 'SpaceGrotesk';

  static bool isDark(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark;

  static Color card(BuildContext c) =>
      isDark(c) ? const Color(0xFF152238) : Colors.white;
  static Color soft(BuildContext c) =>
      isDark(c) ? const Color(0xFF1B2A44) : const Color(0xFFEEF2F8);
  static Color line(BuildContext c) =>
      isDark(c) ? const Color(0xFF25365A) : const Color(0xFFDDE4EE);
  static Color muted(BuildContext c) =>
      isDark(c) ? const Color(0xFF9AABC6) : const Color(0xFF56657C);
  static Color accent(BuildContext c) =>
      isDark(c) ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488);
  static Color accentText(BuildContext c) =>
      isDark(c) ? const Color(0xFF5EEAD4) : const Color(0xFF0B7A70);
  static Color ok(BuildContext c) =>
      isDark(c) ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
  static Color offline(BuildContext c) =>
      isDark(c) ? const Color(0xFF5B6B86) : const Color(0xFF94A3B8);

  static BoxDecoration cardDecoration(BuildContext c, {double radius = 16}) =>
      BoxDecoration(
        color: card(c),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: line(c)),
      );
}

/// Boton cuadrado de 44 px con icono (copiar, mostrar, etc.).
Widget taSquareButton(BuildContext context, IconData icon, String tooltip,
    VoidCallback onPressed,
    {double size = 44}) {
  return Tooltip(
    message: tooltip,
    child: SizedBox(
      width: size,
      height: size,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: TaColors.soft(context),
          foregroundColor: Theme.of(context).textTheme.titleLarge?.color,
          side: BorderSide(color: TaColors.line(context)),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: onPressed,
        child: Icon(icon, size: 18),
      ),
    ),
  );
}
