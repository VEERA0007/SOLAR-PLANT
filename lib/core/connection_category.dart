/// The category of an electricity connection decides two things: which tariff the units are billed at,
/// and whether the PM Surya Ghar rooftop subsidy can be claimed (residential connections only).
///
/// The app keeps the category as one of these words: residential, commercial, industrial, agricultural.
const List<String> kConnectionCategories = ['residential', 'commercial', 'industrial', 'agricultural'];

/// Reads the category from the words a DISCOM bill or portal uses ("Domestic", "LT-II Non-Domestic",
/// "Commercial", "Industry", "Agriculture"). Null when the text says nothing about it.
String? connectionCategoryFrom(String text) {
  final t = text.toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), ' ').trim();
  if (t.isEmpty) return null;
  // "non domestic" is a commercial connection, so it is looked at before "domestic"
  if (t.contains('non domestic') || t.contains('nondomestic') || t.contains('commercial') || t.contains('shop') || t.contains('business')) return 'commercial';
  if (t.contains('industr')) return 'industrial';
  if (t.contains('agri') || t.contains('irrigation') || t.contains('farm')) return 'agricultural';
  if (t.contains('domestic') || t.contains('residential') || t.contains('household') || t.contains('bpl')) return 'residential';
  return null;
}

/// The tariff category of the tariff book ('domestic', 'commercial', 'industrial') for a connection.
/// A farm connection has no tariff of its own in the book, so it is billed like domestic.
String tariffCategoryOf(String connection) => switch (connection) {
      'commercial' => 'commercial',
      'industrial' => 'industrial',
      _ => 'domestic',
    };

/// The connection category for a tariff-book category.
String connectionOfTariff(String tariff) => switch (tariff) {
      'commercial' => 'commercial',
      'industrial' => 'industrial',
      _ => 'residential',
    };

/// The PM Surya Ghar subsidy is for residential connections only.
bool subsidyAllowedFor(String connection) => connection == 'residential';

String connectionLabel(String connection) => switch (connection) {
      'commercial' => 'Commercial',
      'industrial' => 'Industrial',
      'agricultural' => 'Agricultural',
      _ => 'Residential',
    };
