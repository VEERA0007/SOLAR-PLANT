/// The PDF fonts built into the `pdf` package only cover basic Latin letters. This turns the
/// few typographic symbols we might type or paste into plain look-alikes, so nothing prints as a box.
String cleanText(String s) {
  const map = <String, String>{
    '•': '-', '‣': '-', '●': '-', '–': '-', '—': '-', '−': '-',
    '‘': "'", '’': "'", '“': '"', '”': '"', '×': 'x', '≥': '>=', '≤': '<=',
    '₹': 'Rs. ', '✓': '-', '✔': '-', '·': '|', '…': '...', ' ': ' ', '→': '->',
  };
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final m = map[ch];
    if (m != null) {
      b.write(m);
    } else if (r == 10 || (r >= 32 && r <= 126) || (r >= 161 && r <= 255)) {
      b.write(ch);
    }
  }
  return b.toString();
}

/// Like [cleanText], for the Carlito font of the quotation (letters, digits and common punctuation, the dashes, curly
/// quotes, the multiplication sign, the approximately sign and the rupee sign all exist in it). Anything else (for example
/// another script typed by a customer) is left out so it never prints as a box.
String cleanTextWide(String s) {
  const map = <String, String>{'●': '-', '‣': '-', '−': '-', '✓': '-', '✔': '-', '→': '->', ' ': ' ', '​': ''};
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final m = map[ch];
    if (m != null) {
      b.write(m);
    } else if (r == 10 || (r >= 32 && r <= 126) || (r >= 161 && r <= 255) || r == 0x2013 || r == 0x2014 || (r >= 0x2018 && r <= 0x201D) || r == 0x2022 || r == 0x2026 || r == 0x2248 || r == 0x20B9 || r == 0x2264 || r == 0x2265) {
      b.write(ch);
    }
  }
  return b.toString();
}
