import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:leo_association/core/localization/app_localizations.dart';
import 'package:leo_association/features/news/media_category_style.dart';

void main() {
  test('news categories are localized and use distinct semantic colors', () {
    const en = AppLocalizations(Locale('en'));
    final statement = MediaCategoryStyle.resolve(en, type: 'news', category: 'statement');
    final coverage = MediaCategoryStyle.resolve(en, type: 'news', category: 'coverage');
    final academic = MediaCategoryStyle.resolve(en, type: 'news', category: 'academic');

    expect(statement.label, 'Official statement');
    expect(coverage.label, 'Media coverage');
    expect(academic.label, 'Academic');
    expect({statement.color, coverage.color, academic.color}.length, 3);
  });

  test('legacy English achievement values are handled without case sensitivity', () {
    const en = AppLocalizations(Locale('en'));
    final academic = MediaCategoryStyle.resolve(en, type: 'achievement', category: 'ACADEMIC');
    final sports = MediaCategoryStyle.resolve(en, type: 'achievement', category: 'Sports');
    final honor = MediaCategoryStyle.resolve(en, type: 'achievement', category: 'Honouring');
    final initiative = MediaCategoryStyle.resolve(en, type: 'achievement', category: 'Initiative');

    expect(academic.label, 'Academic');
    expect(sports.label, 'Sports');
    expect(honor.label, 'Recognition');
    expect(initiative.label, 'Initiative');
  });

  test('event categories are localized for known English values', () {
    const fr = AppLocalizations(Locale('fr'));
    final workshop = MediaCategoryStyle.resolve(fr, type: 'activity', category: 'WORKSHOP');
    final trip = MediaCategoryStyle.resolve(fr, type: 'activity', category: 'Trip');

    expect(workshop.label, 'Atelier');
    expect(trip.label, 'Sortie');
    expect(workshop.color, isNot(trip.color));
  });
}
