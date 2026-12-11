import 'package:flutter/material.dart';

class Palette {
  final String name;
  final Color background,
      card,
      text,
      muted,
      accent,
      plan,
      dynamicLine,
      good,
      bad;
  const Palette(
    this.name,
    this.background,
    this.card,
    this.text,
    this.muted,
    this.accent,
    this.plan,
    this.dynamicLine,
    this.good,
    this.bad,
  );
  static const all = [
    Palette(
      '雾蓝鼠尾草',
      Color(0xFFF5F7F6),
      Color(0xFFFFFFFF),
      Color(0xFF34454B),
      Color(0xFF84918F),
      Color(0xFF789AB5),
      Color(0xFF8DAE95),
      Color(0xFFD6AA78),
      Color(0xFF729A7C),
      Color(0xFFC47F7F),
    ),
    Palette(
      '奶油暖调',
      Color(0xFFFAF5EB),
      Color(0xFFFFFCF6),
      Color(0xFF51483D),
      Color(0xFFA0988B),
      Color(0xFF849DA9),
      Color(0xFFA4AD80),
      Color(0xFFCD977D),
      Color(0xFF89966D),
      Color(0xFFC08073),
    ),
    Palette(
      '灰紫冷调',
      Color(0xFFF4F2F8),
      Color(0xFFFCFBFE),
      Color(0xFF494457),
      Color(0xFF938DA1),
      Color(0xFF8D91BD),
      Color(0xFF83ABA7),
      Color(0xFFC5A083),
      Color(0xFF729E91),
      Color(0xFFBF8294),
    ),
    Palette(
      '深海夜色',
      Color(0xFF20282F),
      Color(0xFF29343D),
      Color(0xFFE0E7EB),
      Color(0xFF95A4AE),
      Color(0xFF86ABC9),
      Color(0xFF91B5A0),
      Color(0xFFD5B28B),
      Color(0xFF91B5A0),
      Color(0xFFD39494),
    ),
  ];
  ThemeData get theme {
    final dark = background == const Color(0xFF20282F);
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          primary: accent,
          onPrimary: dark ? background : const Color(0xFF172C3A),
          surface: card,
          onSurface: text,
          error: bad,
        );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      fontFamily: 'sans-serif',
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
      ),
      dividerColor: muted.withValues(alpha: .17),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: background,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: muted.withValues(alpha: .15)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontFamily: 'sans-serif',
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: card,
        showDragHandle: true,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: text,
        contentTextStyle: TextStyle(fontFamily: 'sans-serif', color: card),
      ),
    );
  }
}
