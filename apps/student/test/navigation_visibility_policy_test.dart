import 'package:flutter_test/flutter_test.dart';
import 'package:leo_association/shared/utils/navigation_visibility_policy.dart';

void main() {
  group('supportsAutoHideNavigation', () {
    test('allows only the Media landing page', () {
      expect(supportsAutoHideNavigation('/media'), isTrue);
      expect(supportsAutoHideNavigation('/media/detail'), isFalse);
      expect(supportsAutoHideNavigation('/home'), isFalse);
      expect(supportsAutoHideNavigation('/materials'), isFalse);
      expect(supportsAutoHideNavigation('/schedule'), isFalse);
      expect(supportsAutoHideNavigation('/more'), isFalse);
      expect(supportsAutoHideNavigation('/settings'), isFalse);
    });
  });

  group('navigationHideProgressAfterScroll', () {
    test('starts hiding with the first scroll movement and follows its distance', () {
      expect(navigationHideProgressAfterScroll(
        currentProgress: 0,
        scrollDelta: 1,
        location: '/media',
        keyboardVisible: false,
      ), closeTo(1 / 86, 0.00001));
      expect(navigationHideProgressAfterScroll(
        currentProgress: 0,
        scrollDelta: 43,
        location: '/media',
        keyboardVisible: false,
      ), 0.5);
    });

    test('restores at the same rate when scrolling up', () {
      expect(navigationHideProgressAfterScroll(
        currentProgress: 0.7,
        scrollDelta: -17.2,
        location: '/media',
        keyboardVisible: false,
      ), 0.5);
    });

    test('clamps at both ends and ignores other routes and the keyboard', () {
      expect(navigationHideProgressAfterScroll(
        currentProgress: 0.9,
        scrollDelta: 50,
        location: '/media',
        keyboardVisible: false,
      ), 1);
      expect(navigationHideProgressAfterScroll(
        currentProgress: 0.1,
        scrollDelta: -50,
        location: '/media',
        keyboardVisible: false,
      ), 0);
      expect(navigationHideProgressAfterScroll(
        currentProgress: 0.4,
        scrollDelta: 30,
        location: '/home',
        keyboardVisible: false,
      ), 0.4);
      expect(navigationHideProgressAfterScroll(
        currentProgress: 0.4,
        scrollDelta: 30,
        location: '/media',
        keyboardVisible: true,
      ), 0.4);
    });
  });
}
