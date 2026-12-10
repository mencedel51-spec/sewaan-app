/// Display-only "Sewa ..." label for service/category names.
///
/// The seeded category/service names in Supabase are NOT changed by this
/// helper: it only formats a name for display in the UI, so the iconic
/// SEWAAN wording ("Sewa Kuli", "Sewa Urut/Pijit", "Sewa Suruh") is
/// used consistently on screen while the cloud data stays untouched.
///
/// Rules: names that already start with "Sewa " are returned unchanged;
/// a leading "Jasa " is dropped first so "Jasa Angkut" becomes
/// "Sewa Angkut" instead of the redundant "Sewa Jasa Angkut".
String sewaLabel(String name) {
  final trimmed = name.trim();
  if (trimmed.toLowerCase().startsWith('sewa ')) return trimmed;
  final withoutJasa = trimmed.toLowerCase().startsWith('jasa ')
      ? trimmed.substring(5).trim()
      : trimmed;
  return 'Sewa $withoutJasa';
}
