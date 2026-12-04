import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Orbit's dark colours, "Orbit Ink" (DESIGN-OVERHAUL §2.2, DO-1 (a), DO-6 (a)): a near-black page, one
/// surface a step lighter (summary card, sheets, bars), one fill (inputs, chips, pressed rows), a hairline,
/// and an indigo accent that is never a money colour. Widgets read `ColorScheme` / [OrbitTokens]; these
/// constants feed the dark theme and the few dark-only surfaces (lock gate, splash).
abstract final class Palette {
  /// Income only. The accent is [accent].
  static const green = Color(0xFF4CC38A);

  /// Expense and error: 6.5:1 or more on every dark surface.
  static const red = Color(0xFFF2857A);

  /// The page.
  static const black = Color(0xFF0C0D0F);

  /// Bars and the summary surface, one step above the page.
  static const barLow = Color(0xFF16181B);
  static const bar = Color(0xFF16181B);
  static const card = Color(0xFF16181B);

  /// Fill for inputs, chips and pressed or selected rows.
  static const cardHigh = Color(0xFF1E2024);

  /// Hairlines: dividers and the summary card's edge (decorative).
  static const line = Color(0xFF26292E);
  static const gridLine = Color(0xFF2F3338);

  /// Body text: 13.9:1 on the page, under the 14:1 anti-glare bound.
  static const text = Color(0xFFD8DADE);
  static const textDim = Color(0xFFA2A7AF);

  /// Text and icons on the accent.
  static const onAccent = Color(0xFF151A3D);

  /// Accent tint behind a selected chip or segment.
  static const selectedSurface = Color(0xFF23284A);

  /// Disabled or unchosen icons: 3:1 or more on every dark surface (non-text only).
  static const disabledContent = Color(0xFF8A8F97);

  /// Field and unselected-chip boundaries: 4.3:1 or more on page, surface and fill.
  static const controlOutline = Color(0xFF7D838C);

  /// Outline of outlined buttons.
  static const buttonOutline = controlOutline;

  /// Header bar of the entry editor's pickers and keypad: the fill, one step above the panel surface.
  static const panelHeader = cardHigh;

  /// Selection, navigation, links and the one primary action per screen.
  static const accent = Color(0xFFA4AEFF);
  static const destructive = red;

  /// Recents/pause cover and Android window background (Android `orbit_page`): the page.
  static const cover = black;

  /// "Near the limit" marks (status chips, attention rows); the chart amber.
  static const warning = Color(0xFFE8B34B);
}

/// Money colours.
///
/// Dark theme only. Widgets read [OrbitTokens.of] so the light theme gets its own colours; a test keeps
/// these constants out of new code.
abstract final class MoneyColors {
  static const income = Palette.green;
  static const expense = Palette.red;

  /// Transfers are neutral: the secondary text colour.
  static const transfer = Palette.textDim;
}

/// Chart series colours for the dark theme; [OrbitTokens.chart] has the set for the active theme. The first
/// slot is the accent, so a single-series chart doesn't read as income (DESIGN-OVERHAUL §2.2).
const chartColors = [
  Palette.accent,
  Color(0xFF5B8DEF),
  Color(0xFFF5B940),
  Color(0xFFEB5B3C),
  Color(0xFFB57BEE),
  Color(0xFF3CC4D9),
  Color(0xFFF07FB0),
  Color(0xFF9BCF53),
  Color(0xFFF08C4A),
  Color(0xFF7C8CA6),
];

/// Chart series colours for the light theme, same hue order as [chartColors] (F1 §15 D22).
const chartColorsLight = [
  Color(0xFF3F51C7),
  Color(0xFF3A6FD8),
  Color(0xFFA86F00),
  Color(0xFFC4452A),
  Color(0xFF8A55C8),
  Color(0xFF0E8A9C),
  Color(0xFFC2457F),
  Color(0xFF5C8A1E),
  Color(0xFFB8621F),
  Color(0xFF5A6B85),
];

abstract final class OrbitDimensions {
  static const touchTarget = 48.0;
  static const dialogCorner = 8.0;

  /// F1 §15 D20: compact visible sizes close to 0.5. Touch targets stay [touchTarget] and may extend past
  /// the visible box; rows grow with the system font scale.
  static const headerHeight = 56.0;
  static const listRow = 48.0, listRowSupporting = 60.0, listRowMultiline = 76.0;

  /// Visible height of buttons; the hit area is padded to [touchTarget].
  static const buttonHeight = 40.0;

  /// Leading icon in a list row, and the circle behind a transaction's category icon.
  static const rowIcon = 20.0, rowAvatar = 32.0;
  static const keypadKey = 60.0;
}

/// Spacing steps (F9 A). New code uses these instead of hand-written gaps.
abstract final class OrbitSpacing {
  static const xs = 4.0, s = 8.0, m = 12.0, l = 16.0, xl = 24.0, xxl = 32.0;
  static const gutter = l;

  /// P5.2 (F9 r5): app bar → first block, between blocks, section header → card, inside a card.
  /// F1 §15 D20 / DESIGN-OVERHAUL §2.3: 8 dp from the bar to the first content, 24 dp between flat groups
  /// (space replaces borders), 4 dp from a group label to its rows, 12 dp inside the summary card.
  static const screenTop = s, sectionGap = xl, headerToCard = xs, cardPadding = m;
}

/// Corner radii: [small] for buttons, chips' boxes and cards, [large] for sheets, [pill] for chips.
abstract final class OrbitRadius {
  static const small = 8.0, large = 16.0, pill = 999.0;
}

/// Named text roles (F9 A), mapped 1:1 from the sizes the app already uses most. New code uses these
/// instead of raw `fontSize:` values (a test stops the raw count from growing).
///
/// Roles are colourless (F9 r5 B3): pass them through [on] for body text or [dim] for secondary text, or
/// `.copyWith(color: …)` for a semantic colour. A fixed colour here once painted dark-theme white on the
/// light theme.
abstract final class OrbitText {
  static const _tabular = [FontFeature.tabularFigures()];

  /// [style] in the theme's primary text colour (`onSurface`; `Palette.text` in dark).
  static TextStyle on(BuildContext context, TextStyle style) =>
      style.copyWith(color: Theme.of(context).colorScheme.onSurface);

  /// [style] in the theme's secondary text colour (`onSurfaceVariant`; `Palette.textDim` in dark).
  static TextStyle dim(BuildContext context, TextStyle style) =>
      style.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

  /// Scale a named role for content constrained to one line.
  static TextStyle scaled(TextStyle style, double factor) => style.copyWith(fontSize: style.fontSize! * factor);

  /// Top bar title.
  static const screenTitle = TextStyle(fontSize: 18, height: 24 / 18);

  /// Section headers, card titles.
  static const section = TextStyle(fontSize: 16, height: 22 / 16, fontWeight: FontWeight.w600);

  /// List rows and body text.
  static const row = TextStyle(fontSize: 14, height: 19 / 14);

  /// The second line of a row.
  static const rowSecondary = TextStyle(fontSize: 12, height: 16 / 12);

  /// Notes, freshness and coverage lines, chip labels.
  static const caption = TextStyle(fontSize: 12, height: 16 / 12);

  /// Group labels above flat sections and summary blocks (DESIGN-OVERHAUL §2.3); use with [dim].
  static const label = TextStyle(fontSize: 13, height: 18 / 13, fontWeight: FontWeight.w600);

  /// The smallest text (dates under a day number).
  static const micro = TextStyle(fontSize: 12, height: 16 / 12);

  /// Amounts in rows: equal-width digits so columns line up.
  static const amount = TextStyle(fontSize: 14, height: 19 / 14, fontFeatures: _tabular);

  /// The one big number on a card or summary.
  static const amountLarge = TextStyle(
    fontSize: 24,
    height: 30 / 24,
    fontWeight: FontWeight.w600,
    fontFeatures: _tabular,
  );

  /// The one headline figure on a screen (Home's net worth).
  static const displayFigure = TextStyle(
    fontSize: 28,
    height: 34 / 28,
    fontWeight: FontWeight.w600,
    fontFeatures: _tabular,
  );

  /// Amount keypad keys.
  static const keypad = TextStyle(fontSize: 22, height: 28 / 22, fontFeatures: _tabular);

  /// Figures in a summary card's sub-row (Home's assets / liabilities); the caller sets the colour.
  static const summaryFigure = TextStyle(fontSize: 15);
}

/// Light status/navigation icons on transparent bars.
const orbitSystemBars = SystemUiOverlayStyle(
  statusBarColor: Color(0x00000000),
  systemNavigationBarColor: Color(0x00000000),
  systemNavigationBarDividerColor: Color(0x00000000),
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemNavigationBarIconBrightness: Brightness.light,
  systemNavigationBarContrastEnforced: false,
);

/// Dark status/navigation icons on transparent bars, for the light theme.
const orbitSystemBarsLight = SystemUiOverlayStyle(
  statusBarColor: Color(0x00000000),
  systemNavigationBarColor: Color(0x00000000),
  systemNavigationBarDividerColor: Color(0x00000000),
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarContrastEnforced: false,
);

/// System bar icons that contrast with a theme of [brightness].
SystemUiOverlayStyle orbitSystemBarsFor(Brightness brightness) =>
    brightness == Brightness.dark ? orbitSystemBars : orbitSystemBarsLight;

const _darkScheme = ColorScheme.dark(
  primary: Palette.accent,
  onPrimary: Palette.onAccent,
  primaryContainer: Palette.selectedSurface,
  onPrimaryContainer: Palette.accent,
  secondary: Palette.accent,
  onSecondary: Palette.onAccent,
  secondaryContainer: Palette.selectedSurface,
  onSecondaryContainer: Palette.accent,
  surface: Palette.black,
  onSurface: Palette.text,
  onSurfaceVariant: Palette.textDim,
  surfaceContainerLowest: Palette.black,
  surfaceContainerLow: Palette.card,
  surfaceContainer: Palette.cardHigh,
  surfaceContainerHigh: Palette.cardHigh,
  surfaceContainerHighest: Palette.cardHigh,
  outline: Palette.controlOutline,
  outlineVariant: Palette.line,
  error: Palette.red,
  onError: Palette.onAccent,
  // Snackbars: a soft light grey with dark text and an indigo action.
  inverseSurface: Color(0xFFE3E5E8),
  onInverseSurface: Color(0xFF1B1D21),
  inversePrimary: Color(0xFF3F51C7),
);

/// Light "Orbit Ink" (DESIGN-OVERHAUL §2.2): white page, one fill, a second fill for pressed rows, a hairline.
const _lightScheme = ColorScheme.light(
  primary: Color(0xFF3F51C7),
  onPrimary: Colors.white,
  primaryContainer: Color(0xFFEEF0FC),
  onPrimaryContainer: Color(0xFF3F51C7),
  secondary: Color(0xFF3F51C7),
  onSecondary: Colors.white,
  secondaryContainer: Color(0xFFEEF0FC),
  onSecondaryContainer: Color(0xFF3F51C7),
  surface: Colors.white,
  onSurface: Color(0xFF14161A),
  onSurfaceVariant: Color(0xFF5B616B),
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: Color(0xFFF4F5F7),
  surfaceContainer: Color(0xFFF4F5F7),
  surfaceContainerHigh: Color(0xFFECEEF1),
  surfaceContainerHighest: Color(0xFFECEEF1),
  outline: Color(0xFF868C96),
  outlineVariant: Color(0xFFE4E6EA),
  error: Color(0xFFC0392F),
  onError: Colors.white,
  inverseSurface: Color(0xFF22252B),
  onInverseSurface: Color(0xFFF2F3F5),
  inversePrimary: Color(0xFFAEB8FF),
);

/// Money, status and chart colours for the active theme. Use signs or icons alongside the colours.
@immutable
class OrbitTokens extends ThemeExtension<OrbitTokens> {
  const OrbitTokens({
    required this.income,
    required this.expense,
    required this.transfer,
    required this.warning,
    required this.gridLine,
    required this.disabledContent,
    required this.chart,
    required this.incomeContainer,
    required this.expenseContainer,
  });

  final Color income;
  final Color expense;
  final Color transfer;
  final Color warning;

  /// Chart grid and decorative card edges, a step above the row hairline (no `ColorScheme` equivalent).
  final Color gridLine;

  /// Icons for items that are present but not chosen, for example Home edit's unused cards.
  final Color disabledContent;

  /// Chart series colours, 3:1 or more against the page and cards of this theme (F1 §15 D22).
  final List<Color> chart;

  /// Tints behind a small signed pill (income or expense text on it meets 4.5:1).
  final Color incomeContainer;
  final Color expenseContainer;

  /// Income for positive, expense for negative, [neutral] at zero.
  Color balance(num value, Color neutral) => value > 0 ? income : (value < 0 ? expense : neutral);

  static const dark = OrbitTokens(
    income: MoneyColors.income,
    expense: MoneyColors.expense,
    transfer: MoneyColors.transfer,
    warning: Palette.warning,
    gridLine: Palette.gridLine,
    disabledContent: Palette.disabledContent,
    chart: chartColors,
    incomeContainer: Color(0xFF162821),
    expenseContainer: Color(0xFF2E1F1F),
  );

  static const light = OrbitTokens(
    income: Color(0xFF0B7A55),
    expense: Color(0xFFC0392F),
    transfer: Color(0xFF5B616B),
    warning: Color(0xFF8A5A00),
    gridLine: Color(0xFFD5D9DF),
    disabledContent: Color(0xFF6F7680),
    chart: chartColorsLight,
    incomeContainer: Color(0xFFE2EFEB),
    expenseContainer: Color(0xFFF7E7E6),
  );

  static OrbitTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<OrbitTokens>() ?? (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  OrbitTokens copyWith({
    Color? income,
    Color? expense,
    Color? transfer,
    Color? warning,
    Color? gridLine,
    Color? disabledContent,
    List<Color>? chart,
    Color? incomeContainer,
    Color? expenseContainer,
  }) => OrbitTokens(
    income: income ?? this.income,
    expense: expense ?? this.expense,
    transfer: transfer ?? this.transfer,
    warning: warning ?? this.warning,
    gridLine: gridLine ?? this.gridLine,
    disabledContent: disabledContent ?? this.disabledContent,
    chart: chart ?? this.chart,
    incomeContainer: incomeContainer ?? this.incomeContainer,
    expenseContainer: expenseContainer ?? this.expenseContainer,
  );

  @override
  OrbitTokens lerp(OrbitTokens? other, double t) => other == null
      ? this
      : OrbitTokens(
          income: Color.lerp(income, other.income, t)!,
          expense: Color.lerp(expense, other.expense, t)!,
          transfer: Color.lerp(transfer, other.transfer, t)!,
          warning: Color.lerp(warning, other.warning, t)!,
          gridLine: Color.lerp(gridLine, other.gridLine, t)!,
          disabledContent: Color.lerp(disabledContent, other.disabledContent, t)!,
          chart: t < 0.5 ? chart : other.chart,
          incomeContainer: Color.lerp(incomeContainer, other.incomeContainer, t)!,
          expenseContainer: Color.lerp(expenseContainer, other.expenseContainer, t)!,
        );
}

ThemeData orbitTheme({Brightness brightness = Brightness.dark}) {
  final dark = brightness == Brightness.dark;
  final scheme = dark ? _darkScheme : _lightScheme;
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: brightness);
  final t = base.textTheme;
  TextStyle? zero(TextStyle? s) => s?.copyWith(letterSpacing: 0);
  // Component styles below replace the ambient text style, so they carry the theme's font family themselves
  // (otherwise a chip label falls back to the platform's default font; the Linux goldens drew placeholder boxes).
  TextStyle themed(TextStyle s) =>
      s.copyWith(fontFamily: t.bodyLarge?.fontFamily, fontFamilyFallback: t.bodyLarge?.fontFamilyFallback);
  return base.copyWith(
    extensions: [dark ? OrbitTokens.dark : OrbitTokens.light],
    // Flat surfaces (DESIGN-OVERHAUL §2.1): content sits on the page colour in both themes.
    scaffoldBackgroundColor: scheme.surface,
    canvasColor: scheme.surface,
    dividerColor: scheme.outlineVariant,
    textTheme: t.copyWith(
      headlineLarge: t.headlineLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.5),
      headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.5),
      headlineSmall: const TextStyle(fontSize: 18, height: 24 / 18, fontWeight: FontWeight.w700, letterSpacing: 0),
      titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w600),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0),
      // F1 §15 D20: body text 14 sp (M3's 16 sp bodyLarge made rows and fields look magnified).
      bodyLarge: zero(t.bodyLarge)?.copyWith(fontSize: 14, height: 20 / 14),
      bodyMedium: zero(t.bodyMedium),
      bodySmall: zero(t.bodySmall),
      labelLarge: zero(t.labelLarge),
      labelMedium: zero(t.labelMedium),
      labelSmall: zero(t.labelSmall),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: dark ? scheme.surfaceContainerLow : scheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(OrbitDimensions.dialogCorner)),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: dark ? scheme.surfaceContainerLow : scheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(8))),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    // L1: outlined dark buttons instead of filled grey blocks; 8 dp corners; pill chips; hairlines.
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.onSurface,
        side: BorderSide(color: scheme.outline),
        minimumSize: const Size(64, OrbitDimensions.buttonHeight),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(OrbitRadius.small))),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, OrbitDimensions.buttonHeight),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(OrbitRadius.small))),
      ),
    ),
    // Chips (§2.3): unselected on the fill with no border, selected in the accent tint.
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainer,
      selectedColor: scheme.primaryContainer,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: themed(OrbitText.row).copyWith(color: scheme.onSurface),
      showCheckmark: false,
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant),
    // F1 §15 D20: compact rows and fields close to 0.5; hit areas stay 48 dp.
    materialTapTargetSize: MaterialTapTargetSize.padded,
    listTileTheme: ListTileThemeData(
      titleTextStyle: themed(OrbitText.row).copyWith(color: scheme.onSurface),
      subtitleTextStyle: themed(OrbitText.rowSecondary).copyWith(color: scheme.onSurfaceVariant),
      minTileHeight: OrbitDimensions.listRow,
    ),
    // 14 sp input text is shorter than 16 sp, so fields keep a 48 dp minimum to stay a full touch target.
    inputDecorationTheme: const InputDecorationTheme(
      constraints: BoxConstraints(minHeight: OrbitDimensions.touchTarget),
    ),
    splashFactory: InkRipple.splashFactory,
  );
}
