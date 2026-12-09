/// Routes whose primary content is a vertically scrollable reading/list view.
/// Short forms and focused chat routes intentionally keep navigation visible.
bool supportsAutoHideNavigation(String location) {
  const supportedRoutes = <String>[
    '/home',
    '/media',
    '/materials',
    '/downloads',
    '/schedule',
    '/notifications',
  ];

  return supportedRoutes.any(
    (route) => location == route || location.startsWith('$route/'),
  );
}

/// Returns whether a user scroll should hide the bottom navigation.
/// `scrollingDown` means the user is moving deeper into the vertical content.
bool shouldHideNavigationForScroll({
  required String location,
  required double pixels,
  required bool scrollingDown,
  required bool keyboardVisible,
}) {
  if (!supportsAutoHideNavigation(location) || keyboardVisible) return false;
  return scrollingDown && pixels > 48;
}
