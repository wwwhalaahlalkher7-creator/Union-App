import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/features/news/media_hero.dart';

void main() {
  test('Hero tags are stable per content and unique across types and ids', () {
    final newsTag = contentMediaHeroTag('news', '42');
    expect(newsTag, contentMediaHeroTag('news', '42'));
    expect(newsTag, isNot(contentMediaHeroTag('achievement', '42')));
    expect(newsTag, isNot(contentMediaHeroTag('news', '43')));
  });
}
