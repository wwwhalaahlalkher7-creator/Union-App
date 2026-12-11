/// Bottom navigation auto-hide is intentionally restricted to the Media
/// landing page. Detail views and every other section keep it visible.
bool supportsAutoHideNavigation(String location) => location == '/media';

/// Maps scroll movement to navigation displacement. Positive scroll deltas hide
/// the bar; negative deltas restore it. One navigation height of scrolling
/// moves it fully out of view, with no timer-based animation lag.
double navigationHideProgressAfterScroll({
  required double currentProgress,
  required double scrollDelta,
  required String location,
  required bool keyboardVisible,
  double distanceToHide = 86,
}) {
  if (!supportsAutoHideNavigation(location) || keyboardVisible ||
      distanceToHide <= 0 || scrollDelta == 0) {
    return currentProgress.clamp(0.0, 1.0).toDouble();
  }
  return (currentProgress + scrollDelta / distanceToHide)
      .clamp(0.0, 1.0)
      .toDouble();
}
