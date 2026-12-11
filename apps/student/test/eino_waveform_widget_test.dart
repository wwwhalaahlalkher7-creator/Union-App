import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('audio_waveforms recorder view can be mounted without starting recording', (tester) async {
    final controller = RecorderController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AudioWaveforms(
            recorderController: controller,
            size: const Size(280, 36),
            waveStyle: const WaveStyle(
              waveThickness: 2,
              spacing: 3,
              showMiddleLine: false,
              extendWaveform: true,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(AudioWaveforms), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
