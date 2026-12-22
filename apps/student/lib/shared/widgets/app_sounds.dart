import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Short interface sounds. They never take audio focus from other apps.
class AppSounds {
  AppSounds._();

  static const _key = 'ui_sounds_enabled';
  static bool enabled = true;
  static AudioPlayer? _player;

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    enabled = prefs.getBool(_key) ?? true;
  }

  static Future<void> setEnabled(bool value) async {
    enabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, value);
  }

  static void send() => unawaited(_play('sounds/send.wav'));

  static void success() => unawaited(_play('sounds/success.wav'));

  static Future<void> _play(String asset) async {
    if (!enabled) return;
    try {
      var player = _player;
      if (player == null) {
        player = _player = AudioPlayer();
        await player.setAudioContext(AudioContext(
          android: const AudioContextAndroid(
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.assistanceSonification,
            audioFocus: AndroidAudioFocus.none,
          ),
          iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
        ));
      }
      await player.stop();
      await player.play(AssetSource(asset));
    } catch (_) {
      // Sound is decorative: it must never break the action itself.
    }
  }
}
