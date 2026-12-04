/// D6: Orbit has no payee field, so an entry's title acts as one. Titles are grouped ignoring case,
/// extra spaces and a trailing reference number ("SWIGGY*1234" and "Swiggy  #88" are both "swiggy").
abstract final class MerchantKey {
  static const noTitle = 'No title';

  /// Trailing reference: separators followed by a run that holds at least one digit and no letters.
  static final _reference = RegExp(r'[\s*#/:_.-]*[*#]?[\d][\d\s/:_.-]*$');
  static final _spaces = RegExp(r'\s+');

  /// The title as shown, with the reference removed and spaces collapsed; [noTitle] when nothing is left.
  static String display(String title) {
    final collapsed = title.trim().replaceAll(_spaces, ' ');
    final stripped = collapsed.replaceFirst(_reference, '').trim();
    // A title that is only a number ("1234") keeps the number rather than becoming "No title".
    final shown = stripped.isEmpty ? collapsed : stripped;
    return shown.isEmpty ? noTitle : shown;
  }

  /// The grouping key: [display] in lower case.
  static String of(String title) {
    final shown = display(title);
    return shown == noTitle ? '' : shown.toLowerCase();
  }
}
