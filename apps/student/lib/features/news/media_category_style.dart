import 'package:material_ui/material_ui.dart';

import '../../core/localization/app_localizations.dart';

class MediaCategoryStyle {
  const MediaCategoryStyle(this.label, this.color);
  final String label;
  final Color color;

  Color get foreground => Colors.white;

  static MediaCategoryStyle resolve(
    AppLocalizations l10n, {
    required String type,
    String? category,
    String? fallback,
  }) {
    final raw = (category ?? '').trim();
    final key = raw.toLowerCase();
    final lang = l10n.locale.languageCode;
    if (type == 'news') {
      return switch (key) {
        'statement' || 'بيان رسمي' || 'بيان' => MediaCategoryStyle(_text(lang, 'بيان رسمي', 'Official statement', 'Déclaration officielle'), const Color(0xFF2457A6)),
        'coverage' || 'تغطية إعلامية' || 'تغطية' => MediaCategoryStyle(_text(lang, 'تغطية إعلامية', 'Media coverage', 'Couverture médiatique'), const Color(0xFF087F8C)),
        'academic' || 'نشاط أكاديمي' || 'أكاديمي' => MediaCategoryStyle(_text(lang, 'نشاط أكاديمي', 'Academic', 'Activité académique'), const Color(0xFF287A4B)),
        _ => MediaCategoryStyle(_text(lang, 'إعلان هام', 'Important announcement', 'Annonce importante'), const Color(0xFFB45309)),
      };
    }
    if (type == 'achievement') {
      final value = raw.isEmpty ? (fallback ?? '') : raw;
      final achievementKey = value.trim().toLowerCase();
      return switch (achievementKey) {
        'أكاديمي' || 'academic' || 'academic achievement' => MediaCategoryStyle(_text(lang, 'أكاديمي', 'Academic', 'Académique'), const Color(0xFF2563A6)),
        'رياضي' || 'sport' || 'sports' => MediaCategoryStyle(_text(lang, 'رياضي', 'Sports', 'Sportif'), const Color(0xFF23844A)),
        'تكريم' || 'honoring' || 'honouring' || 'recognition' => MediaCategoryStyle(_text(lang, 'تكريم', 'Recognition', 'Distinction'), const Color(0xFF8652A6)),
        'قيادة' || 'leadership' => MediaCategoryStyle(_text(lang, 'قيادة', 'Leadership', 'Leadership'), const Color(0xFF9A6816)),
        'تاريخي' || 'historic' || 'historical' => MediaCategoryStyle(_text(lang, 'تاريخي', 'Historic', 'Historique'), const Color(0xFF526272)),
        'مبادرة' || 'initiative' => MediaCategoryStyle(_text(lang, 'مبادرة', 'Initiative', 'Initiative'), const Color(0xFF087F8C)),
        _ => MediaCategoryStyle(value.isEmpty ? _text(lang, 'إنجاز', 'Achievement', 'Réalisation') : value, const Color(0xFF6D5AA6)),
      };
    }
    if (raw.isEmpty) return MediaCategoryStyle(fallback ?? _text(lang, 'فعالية', 'Event', 'Événement'), const Color(0xFF087F8C));
    final knownActivities = <String, (String, String, String, Color)>{
      'ورشة': ('ورشة عمل', 'Workshop', 'Atelier', const Color(0xFF087F8C)),
      'workshop': ('ورشة عمل', 'Workshop', 'Atelier', const Color(0xFF087F8C)),
      'مسابقة': ('مسابقة', 'Competition', 'Concours', const Color(0xFF9A6816)),
      'competition': ('مسابقة', 'Competition', 'Concours', const Color(0xFF9A6816)),
      'ندوة': ('ندوة', 'Seminar', 'Séminaire', const Color(0xFF2563A6)),
      'seminar': ('ندوة', 'Seminar', 'Séminaire', const Color(0xFF2563A6)),
      'محاضرة': ('محاضرة', 'Lecture', 'Conférence', const Color(0xFF6D4C9A)),
      'lecture': ('محاضرة', 'Lecture', 'Conférence', const Color(0xFF6D4C9A)),
      'معرض': ('معرض', 'Exhibition', 'Exposition', const Color(0xFFAD5B36)),
      'exhibition': ('معرض', 'Exhibition', 'Exposition', const Color(0xFFAD5B36)),
      'اجتماع': ('اجتماع', 'Meeting', 'Réunion', const Color(0xFF526272)),
      'meeting': ('اجتماع', 'Meeting', 'Réunion', const Color(0xFF526272)),
      'رحلة': ('رحلة', 'Trip', 'Sortie', const Color(0xFF23844A)),
      'trip': ('رحلة', 'Trip', 'Sortie', const Color(0xFF23844A)),
    };
    final known = knownActivities[key];
    if (known != null) return MediaCategoryStyle(_text(lang, known.$1, known.$2, known.$3), known.$4);
    // Stable, distinct colors for free-form event categories without storing English-only labels in the UI.
    const palette = <Color>[
      Color(0xFF087F8C), Color(0xFF9A6816), Color(0xFF2563A6),
      Color(0xFF23844A), Color(0xFF8652A6), Color(0xFFAD5B36),
      Color(0xFF526272), Color(0xFFB04463),
    ];
    var hash = 0;
    for (final rune in key.runes) { hash = (hash * 31 + rune) & 0x7fffffff; }
    return MediaCategoryStyle(raw, palette[hash % palette.length]);
  }

  static String _text(String lang, String ar, String en, String fr) =>
      lang == 'en' ? en : lang == 'fr' ? fr : ar;
}

class MediaCategoryChip extends StatelessWidget {
  const MediaCategoryChip({super.key, required this.type, required this.category, this.fallback});
  final String type;
  final String? category;
  final String? fallback;

  @override
  Widget build(BuildContext context) {
    final style = MediaCategoryStyle.resolve(
      AppLocalizations.of(context),
      type: type,
      category: category,
      fallback: fallback,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: style.color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text(
          style.label,
          style: TextStyle(color: style.foreground, fontSize: 10, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}
