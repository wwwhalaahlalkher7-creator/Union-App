#!/usr/bin/env bash
set -euo pipefail

# Run from apps/student after `flutter pub get`.
dart run launcher_icons
dart run tool/generate_seasonal_launcher_icons.dart
