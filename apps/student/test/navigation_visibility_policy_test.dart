import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/shared/utils/navigation_visibility_policy.dart';

void main() {
  group('supportsAutoHideNavigation', () {
    test('allows long-reading routes and their detail descendants', () {
      expect(supportsAutoHideNavigation('/home'), isTrue);
      expect(supportsAutoHideNavigation('/media'), isTrue);
      expect(supportsAutoHideNavigation('/media/detail'), isTrue);
      expect(supportsAutoHideNavigation('/materials/subject/42'), isTrue);
      expect(supportsAutoHideNavigation('/downloads'), isTrue);
      expect(supportsAutoHideNavigation('/schedule'), isTrue);
      expect(supportsAutoHideNavigation('/notifications'), isTrue);
    });

    test('keeps short forms and focused routes visible', () {
      expect(supportsAutoHideNavigation('/more'), isFalse);
      expect(supportsAutoHideNavigation('/settings'), isFalse);
      expect(supportsAutoHideNavigation('/feedback'), isFalse);
      expect(supportsAutoHideNavigation('/eino'), isFalse);
      expect(supportsAutoHideNavigation('/login'), isFalse);
    });
  });

  test('hides only while scrolling down on an eligible route', () {
    expect(
      shouldHideNavigationForScroll(
        location: '/media',
        pixels: 80,
        scrollingDown: true,
        keyboardVisible: false,
      ),
      isTrue,
    );
    expect(
      shouldHideNavigationForScroll(
        location: '/media',
        pixels: 20,
        scrollingDown: true,
        keyboardVisible: false,
      ),
      isFalse,
    );
    expect(
      shouldHideNavigationForScroll(
        location: '/media',
        pixels: 80,
        scrollingDown: false,
        keyboardVisible: false,
      ),
      isFalse,
    );
    expect(
      shouldHideNavigationForScroll(
        location: '/settings',
        pixels: 80,
        scrollingDown: true,
        keyboardVisible: false,
      ),
      isFalse,
    );
    expect(
      shouldHideNavigationForScroll(
        location: '/media',
        pixels: 80,
        scrollingDown: true,
        keyboardVisible: true,
      ),
      isFalse,
    );
  });
}
