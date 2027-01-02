import 'package:flutter/material.dart';

/// DolApp renkleri: "DolApp UI Fikirleri" panosundaki çizimlerden (U02).
/// Ekranlarda Colors.green gibi elle renk yazmayın, bunları kullanın (U03).
class AppColors {
  // Yeşiller
  static const primary = Color(0xFF2E7D32);     // üst bölüm, ana düğme
  static const primaryDark = Color(0xFF1F5F24); // bağlantı, seçili sekme, "Hepsi dolabında"
  static const primaryDarker = Color(0xFF174A1B);
  static const primarySoft = Color(0xFFDCEBD9); // seçili sekme simgesinin içi
  static const successSoft = Color(0xFFDDEFCB); // açık yeşil kart

  // Zemin ve yazı
  static const background = Color(0xFFFFF9EC); // krem sayfa zemini
  static const surface = Color(0xFFFFFFFF);     // kart, form alanı, alt menü
  static const surfaceWarm = Color(0xFFF4F1E8);
  static const ink = Color(0xFF1B211A);         // ana yazı
  static const inkSoft = Color(0xFF586156);     // ikincil yazı, pasif sekme
  static const inkMuted = Color(0xFF454E43);
  static const border = Color(0xFFCFC7B0);      // form alanı çerçevesi
  static const divider = Color(0xFFE2D8BE);

  // Vurgular
  static const secondary = Color(0xFFFFD34D);   // sarı: pırıltı, profil yuvarlağı
  static const amber = Color(0xFFFFB81F);
  static const danger = Color(0xFFD0391F);      // SKT geçti, kırmızı uyarı
  static const dangerDark = Color(0xFFA8240F);
  static const dangerSoft = Color(0xFFFFDCD3);
  static const warning = Color(0xFFA34700);     // "Eksik: ..." ve SKT yaklaşıyor yazısı
  static const warningSoft = Color(0xFFFFE9B5);
  static const heart = Color(0xFFC62828);       // favori kalbi
}

/// Desenli üst bölümün renkleri; her ekranın kendi tonu var.
enum HeaderTone {
  green(Color(0xFF2E7D32), 'green', Colors.white),  // Giriş, Ana Sayfa, Dolabım
  yellow(Color(0xFFFFC83D), 'yellow', AppColors.ink), // Kayıt, Tarifler, Ürün ekle
  blue(Color(0xFF14506B), 'blue', Colors.white),    // Asistan
  red(Color(0xFFC7421F), 'red', Colors.white),      // Profil
  pink(Color(0xFFF06C93), 'pink', Colors.white);    // Favoriler

  final Color background;
  final String pattern; // assets/cizimler/patterns/pat-<pattern>.svg
  final Color foreground;
  const HeaderTone(this.background, this.pattern, this.foreground);

  String get patternAsset => 'assets/cizimler/patterns/pat-$pattern.svg';
}

/// Tarif türleri: kartın zemin ve yazı rengi, etiketi ve çizimi.
/// Başak'ın ortak tarif kartı (U04) ve tür sekmeleri (U07) bunu kullanır.
class CourseStyle {
  final String label;
  final Color background;
  final Color ink;
  final String art; // assets/cizimler/food/<art>.svg
  const CourseStyle(this.label, this.background, this.ink, this.art);

  String get artAsset => 'assets/cizimler/food/$art.svg';

  static const all = CourseStyle('Hepsi', Color(0xFFFFE3A3), AppColors.primaryDark, 'all');

  static const byId = <String, CourseStyle>{
    'main': CourseStyle('Ana yemek', Color(0xFFFFD9C7), Color(0xFF8A2F14), 'main'),
    'soup': CourseStyle('Çorba', Color(0xFFFFE3B0), Color(0xFF7A4300), 'soup'),
    'salad': CourseStyle('Salata', Color(0xFFE2F2C4), Color(0xFF4A5A10), 'salad'),
    'side': CourseStyle('Pilav, makarna', Color(0xFFCFE8F3), Color(0xFF14506B), 'side'),
    'meze': CourseStyle('Meze', Color(0xFFD5EBCB), Color(0xFF2B5A2A), 'meze'),
    'pastry': CourseStyle('Hamur işi', Color(0xFFF7E0C0), Color(0xFF6B431A), 'pastry'),
    'dessert': CourseStyle('Tatlı', Color(0xFFFFDCE6), Color(0xFF86254F), 'dessert'),
    'breakfast': CourseStyle('Kahvaltılık', Color(0xFFFFE9A8), Color(0xFF6E4B00), 'breakfast'),
    'drink': CourseStyle('İçecek', Color(0xFFFFF0B3), Color(0xFF5F4A00), 'drink'),
  };

  /// Türü bilinmeyen tarif "Hepsi" görünümüyle gösterilir.
  static CourseStyle of(String? courseId) => byId[courseId] ?? all;
}

class AppTheme {
  static const fontFamily = 'Figtree';

  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      onPrimary: Colors.white,
      secondary: AppColors.secondary,
      onSecondary: AppColors.ink,
      error: AppColors.danger,
      surface: AppColors.surface,
      onSurface: AppColors.ink,
    );

    final base = ThemeData(useMaterial3: true, fontFamily: fontFamily, colorScheme: scheme);
    final text = base.textTheme.apply(bodyColor: AppColors.ink, displayColor: AppColors.ink);

    const buttonText = TextStyle(fontFamily: fontFamily, fontSize: 16, fontWeight: FontWeight.w700);
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    OutlineInputBorder field(Color c, [double w = 1.5]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: c, width: w),
    );

    return base.copyWith(
      scaffoldBackgroundColor: AppColors.background,
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(
            fontSize: 28, height: 34 / 28, fontWeight: FontWeight.w800, letterSpacing: -0.5),
        headlineSmall: text.headlineSmall?.copyWith(
            fontSize: 24, height: 30 / 24, fontWeight: FontWeight.w800, letterSpacing: -0.4),
        titleLarge: text.titleLarge?.copyWith(fontSize: 18, fontWeight: FontWeight.w700),
        titleMedium: text.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w700),
        bodyLarge: text.bodyLarge?.copyWith(fontSize: 16),
        bodyMedium: text.bodyMedium?.copyWith(fontSize: 15),
        bodySmall: text.bodySmall?.copyWith(fontSize: 13, color: AppColors.inkSoft),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
            fontFamily: fontFamily, fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.ink),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        hintStyle: const TextStyle(color: AppColors.inkSoft, fontWeight: FontWeight.w500),
        labelStyle: const TextStyle(color: AppColors.inkSoft, fontWeight: FontWeight.w600),
        floatingLabelStyle: const TextStyle(color: AppColors.primaryDark, fontWeight: FontWeight.w700),
        helperStyle: const TextStyle(color: AppColors.inkSoft, fontSize: 13),
        errorStyle: const TextStyle(color: AppColors.danger, fontSize: 13, fontWeight: FontWeight.w600),
        errorMaxLines: 3,
        border: field(AppColors.border),
        enabledBorder: field(AppColors.border),
        focusedBorder: field(AppColors.primary, 2),
        errorBorder: field(AppColors.danger),
        focusedErrorBorder: field(AppColors.danger, 2),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size.fromHeight(52),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primaryDark,
          minimumSize: const Size(0, 48),
          shape: buttonShape,
          side: const BorderSide(color: AppColors.border, width: 1.5),
          textStyle: buttonText.copyWith(fontSize: 15),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primaryDark,
          minimumSize: const Size(44, 44),
          textStyle: buttonText.copyWith(fontSize: 15),
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.surface,
        selectedColor: AppColors.primaryDark,
        // Seçili değilken koyu yazı, seçiliyken (koyu yeşil zemin) beyaz yazı ve beyaz tik
        checkmarkColor: Colors.white,
        labelStyle: TextStyle(
          fontFamily: fontFamily,
          fontWeight: FontWeight.w700,
          color: WidgetStateColor.resolveWith(
              (states) => states.contains(WidgetState.selected) ? Colors.white : AppColors.ink),
        ),
        secondaryLabelStyle: const TextStyle(
            fontFamily: fontFamily, fontWeight: FontWeight.w700, color: Colors.white),
        shape: const StadiumBorder(),
        side: BorderSide.none,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.ink,
        contentTextStyle: const TextStyle(fontFamily: fontFamily, color: Colors.white, fontSize: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      dividerTheme: const DividerThemeData(color: AppColors.divider, thickness: 1),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.primary),
    );
  }
}