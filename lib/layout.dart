/// Shared horizontal rails and the safe-area clearance below the overview.
abstract final class AppLayout {
  static const double pageInset = 20;
  static const double cardInset = 16;
  static const double firstPageGap = 20;
  // Split the former timestamp row equally above and below the plot.
  static double chartExtraGap({required bool compact, required bool wide}) =>
      wide ? 0 : (compact ? 8 : 16);
  static const double topButtonSize = 48;
  static const double recordsBottomGap = pageInset + topButtonSize + 16;
}
