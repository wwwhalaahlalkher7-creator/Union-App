import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/data/repositories/eino_repository.dart';

void main() {
  group('EinoSuggestedAction', () {
    test('accepts only supported navigation destinations', () {
      final valid = EinoSuggestedAction.fromJson({
        'type': 'navigate',
        'target': 'schedule',
        'label': 'الجدول الدراسي',
      });
      final invalid = EinoSuggestedAction.fromJson({
        'type': 'navigate',
        'target': 'https://example.com',
        'label': 'فتح رابط',
      });

      final passwordGuide = EinoSuggestedAction.fromJson({
        'type': 'navigate',
        'target': 'account-settings',
        'guide': true,
        'label': 'شرح تغيير كلمة المرور',
      });
      final invalidGuide = EinoSuggestedAction.fromJson({
        'type': 'navigate',
        'target': 'https://example.com',
        'guide': true,
        'label': 'رابط خارجي',
      });

      expect(valid.isValid, isTrue);
      expect(invalid.isValid, isFalse);
      expect(passwordGuide.isValid, isTrue);
      expect(invalidGuide.isValid, isFalse);
    });

    test('accepts bounded notification-read actions only', () {
      final valid = EinoSuggestedAction.fromJson({
        'type': 'mark_notifications_read',
        'ids': ['one', 'two'],
        'label': 'وضع الإشعارات كمقروءة',
      });
      final empty = EinoSuggestedAction.fromJson({
        'type': 'mark_notifications_read',
        'ids': <String>[],
        'label': 'وضع الإشعارات كمقروءة',
      });
      final tooMany = EinoSuggestedAction.fromJson({
        'type': 'mark_notifications_read',
        'ids': List<String>.generate(11, (index) => 'id-$index'),
        'label': 'وضع الإشعارات كمقروءة',
      });

      expect(valid.isValid, isTrue);
      expect(empty.isValid, isFalse);
      expect(tooMany.isValid, isFalse);
    });
  });
}
