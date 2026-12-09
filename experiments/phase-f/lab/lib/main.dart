import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:image/image.dart' as img;
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pinput/pinput.dart';

void main() => runApp(const PhaseFLabApp());

final CacheManager _phaseCache = CacheManager(
  Config(
    'trinex_phase_f_image_cache',
    stalePeriod: const Duration(days: 7),
    maxNrOfCacheObjects: 60,
  ),
);

class PhaseFLabApp extends StatelessWidget {
  const PhaseFLabApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TRINEX Phase F Lab',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF63F925)),
        useMaterial3: true,
      ),
      home: const PhaseFHome(),
    );
  }
}

class PhaseFHome extends StatelessWidget {
  const PhaseFHome({super.key});

  @override
  Widget build(BuildContext context) {
    const pages = <(String, Widget)>[
      ('Image cache', ImageCacheComparison()),
      ('Image compression', ImageCompressionComparison()),
      ('Connectivity', ConnectivityComparison()),
      ('OTP / Pinput', OtpComparison()),
      ('Audio waveform', AudioWaveformComparison()),
      ('Lottie', LottieComparison()),
    ];
    return DefaultTabController(
      length: pages.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('TRINEX — Phase F Lab'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Cache'),
              Tab(text: 'Compress'),
              Tab(text: 'Network'),
              Tab(text: 'OTP'),
              Tab(text: 'Audio'),
              Tab(text: 'Lottie'),
            ],
          ),
        ),
        body: TabBarView(children: pages.map((page) => page.$2).toList()),
      ),
    );
  }
}

class ImageCacheComparison extends StatefulWidget {
  const ImageCacheComparison({super.key});

  @override
  State<ImageCacheComparison> createState() => _ImageCacheComparisonState();
}

class _ImageCacheComparisonState extends State<ImageCacheComparison> {
  final _url = TextEditingController(
    text: 'https://images.unsplash.com/photo-1518005020951-eccb494ad742?w=1200&q=85',
  );
  int _reload = 0;
  String _message = 'Use the same stable URL in both columns.';

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _clearCache() async {
    await _phaseCache.emptyCache();
    if (!mounted) return;
    setState(() {
      _reload++;
      _message = 'Package disk cache cleared. Run a cold load, then reopen.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final url = _url.text.trim();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Compare the production-style Image.network path with disk caching.'),
        const SizedBox(height: 12),
        TextField(
          controller: _url,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: 'Stable image URL'),
          onSubmitted: (_) => setState(() => _reload++),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          FilledButton(onPressed: () => setState(() => _reload++), child: const Text('Reload both')),
          OutlinedButton(onPressed: _clearCache, child: const Text('Clear disk cache')),
        ]),
        Text(_message),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _ImageColumn(
            title: 'Image.network',
            key: ValueKey('network-$_reload'),
            child: Image.network(
              url,
              width: double.infinity,
              height: 190,
              fit: BoxFit.cover,
              cacheWidth: 720,
              errorBuilder: (_, __, ___) => const _ImageError(),
            ),
          )),
          const SizedBox(width: 10),
          Expanded(child: _ImageColumn(
            title: 'CachedNetworkImage',
            key: ValueKey('cached-$_reload'),
            child: CachedNetworkImage(
              imageUrl: url,
              cacheManager: _phaseCache,
              width: double.infinity,
              height: 190,
              fit: BoxFit.cover,
              memCacheWidth: 720,
              maxWidthDiskCache: 1200,
              placeholder: (_, __) => const _ImageLoading(),
              errorWidget: (_, __, ___) => const _ImageError(),
            ),
          )),
        ]),
        const SizedBox(height: 12),
        const _Notice(
          'Measure bytes and cache hits with DevTools/network logs. Flutter web does not receive the same disk-cache behavior from this package; this comparison targets native apps.',
        ),
      ],
    );
  }
}

class _ImageColumn extends StatelessWidget {
  const _ImageColumn({super.key, required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [Text(title, style: Theme.of(context).textTheme.titleSmall), const SizedBox(height: 6), ClipRRect(borderRadius: BorderRadius.circular(12), child: child)],
      );
}

class _ImageLoading extends StatelessWidget {
  const _ImageLoading();
  @override
  Widget build(BuildContext context) => const SizedBox(height: 190, child: Center(child: CircularProgressIndicator()));
}

class _ImageError extends StatelessWidget {
  const _ImageError();
  @override
  Widget build(BuildContext context) => const SizedBox(height: 190, child: Center(child: Icon(Icons.broken_image_outlined)));
}

class ImageCompressionComparison extends StatefulWidget {
  const ImageCompressionComparison({super.key});
  @override
  State<ImageCompressionComparison> createState() => _ImageCompressionComparisonState();
}

class _ImageCompressionComparisonState extends State<ImageCompressionComparison> {
  Uint8List? _source;
  Uint8List? _dartOutput;
  Uint8List? _nativeOutput;
  String _name = 'No image selected';
  String _report = 'Choose an image to compare the existing Dart/isolate pipeline with native compression.';
  bool _busy = false;

  Future<void> _pick() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    final file = picked?.files.single;
    if (file?.bytes == null) return;
    setState(() {
      _source = file!.bytes;
      _name = file.name;
      _dartOutput = null;
      _nativeOutput = null;
      _report = 'Ready: ${file.size} bytes';
    });
  }

  Future<void> _compare() async {
    final input = _source;
    if (input == null || _busy) return;
    setState(() => _busy = true);
    try {
      final dartWatch = Stopwatch()..start();
      final dartBytes = await compute(_compressLikeProduction, input);
      dartWatch.stop();

      final nativeWatch = Stopwatch()..start();
      final nativeBytes = await _compressNativeEquivalent(input);
      nativeWatch.stop();

      final dartInfo = img.decodeImage(dartBytes);
      final nativeInfo = nativeBytes == null ? null : img.decodeImage(nativeBytes);
      if (!mounted) return;
      setState(() {
        _dartOutput = dartBytes;
        _nativeOutput = nativeBytes;
        _report = [
          'Source: ${input.length} bytes',
          'Dart/isolate: ${dartBytes.length} bytes • ${dartWatch.elapsedMilliseconds} ms • ${dartInfo?.width}×${dartInfo?.height}',
          'Native: ${nativeBytes?.length ?? 'unsupported'} bytes • ${nativeWatch.elapsedMilliseconds} ms • ${nativeInfo?.width}×${nativeInfo?.height}',
          'Run at least 5 times on the same device. Include selection/decode costs consistently and visually inspect text, edges, EXIF orientation, and transparency.',
        ].join('\n');
      });
    } catch (error) {
      if (mounted) setState(() => _report = 'Comparison failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Baseline mirrors apps/admin/lib/src/utils/content_image_compression.dart. Native compression is a candidate only for platforms supported by the plugin.'),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: _busy ? null : _pick, icon: const Icon(Icons.image_outlined), label: Text(_name)),
          FilledButton.icon(onPressed: _busy || _source == null ? null : _compare, icon: const Icon(Icons.speed_rounded), label: Text(_busy ? 'Comparing…' : 'Run both paths')),
          const SizedBox(height: 12),
          SelectableText(_report),
          const SizedBox(height: 12),
          if (_source != null) _Preview(title: 'Original', bytes: _source!),
          if (_dartOutput != null) _Preview(title: 'Dart / isolate', bytes: _dartOutput!),
          if (_nativeOutput != null) _Preview(title: 'Native plugin', bytes: _nativeOutput!),
        ],
      );
}

Uint8List _compressLikeProduction(Uint8List input) {
  final decoded = img.decodeImage(input);
  if (decoded == null) throw const FormatException('Unsupported image');
  var image = decoded;
  const maxDimension = 2400;
  if (image.width > maxDimension || image.height > maxDimension) {
    image = img.copyResize(
      image,
      width: image.width >= image.height ? maxDimension : null,
      height: image.height > image.width ? maxDimension : null,
      interpolation: img.Interpolation.average,
    );
  }
  for (final quality in <int>[92, 89, 86, 82, 78]) {
    final bytes = Uint8List.fromList(img.encodeJpg(image, quality: quality));
    if (bytes.length <= 2 * 1024 * 1024) return bytes;
  }
  final last = Uint8List.fromList(img.encodeJpg(image, quality: 75));
  if (last.length > 3 * 1024 * 1024) throw const FormatException('Image exceeds 3 MB after compression');
  return last;
}

Future<Uint8List?> _compressNativeEquivalent(Uint8List input) async {
  final decoded = img.decodeImage(input);
  if (decoded == null) throw const FormatException('Unsupported image');
  final scale = math.min(1.0, 2400 / math.max(decoded.width, decoded.height));
  final targetWidth = (decoded.width * scale).round().clamp(1, 2400).toInt();
  final targetHeight = (decoded.height * scale).round().clamp(1, 2400).toInt();
  Uint8List? last;
  for (final quality in <int>[92, 89, 86, 82, 78, 75]) {
    last = await FlutterImageCompress.compressWithList(
      input,
      minWidth: targetWidth,
      minHeight: targetHeight,
      quality: quality,
      format: CompressFormat.jpeg,
      keepExif: false,
    );
    if (last.length <= 2 * 1024 * 1024) return last;
  }
  if (last != null && last.length > 3 * 1024 * 1024) {
    throw const FormatException('Native output exceeds 3 MB');
  }
  return last;
}

class _Preview extends StatelessWidget {
  const _Preview({required this.title, required this.bytes});
  final String title;
  final Uint8List bytes;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$title • ${bytes.length} bytes'),
          const SizedBox(height: 6),
          ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(bytes, height: 150, width: double.infinity, fit: BoxFit.contain)),
        ]),
      );
}

class ConnectivityComparison extends StatefulWidget {
  const ConnectivityComparison({super.key});
  @override
  State<ConnectivityComparison> createState() => _ConnectivityComparisonState();
}

class _ConnectivityComparisonState extends State<ConnectivityComparison> {
  final _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  List<ConnectivityResult> _results = const [];
  String _note = 'Checking network interfaces…';

  @override
  void initState() {
    super.initState();
    _refresh();
    _subscription = _connectivity.onConnectivityChanged.listen((results) {
      if (mounted) setState(() => _results = results);
    });
  }

  Future<void> _refresh() async {
    try {
      final results = await _connectivity.checkConnectivity();
      if (mounted) setState(() => _results = results);
    } catch (error) {
      if (mounted) setState(() => _note = 'Connectivity query failed: $error');
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        Text('Interfaces: ${_results.isEmpty ? 'unknown' : _results.map((e) => e.name).join(', ')}'),
        const SizedBox(height: 8),
        FilledButton(onPressed: _refresh, child: const Text('Refresh interface state')),
        const SizedBox(height: 12),
        const _Notice('This is not an Internet reachability test. A Wi-Fi/mobile transport can exist while DNS, a captive portal, the public Internet, or the TRINEX API is unavailable. Do not call OfflineState.markOnline() from this result; only a successful API response should establish that.'),
        const SizedBox(height: 8),
        Text(_note),
      ]);
}

class OtpComparison extends StatefulWidget {
  const OtpComparison({super.key});
  @override
  State<OtpComparison> createState() => _OtpComparisonState();
}

class _OtpComparisonState extends State<OtpComparison> {
  final _controller = TextEditingController();
  String _completed = 'Not completed';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = PinTheme(
      width: 44,
      height: 54,
      textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outline),
        borderRadius: BorderRadius.circular(12),
      ),
    );
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Pinput candidate, configured for a six-digit email recovery code.'),
      const SizedBox(height: 18),
      Directionality(
        textDirection: TextDirection.ltr,
        child: Pinput(
          length: 6,
          controller: _controller,
          keyboardType: TextInputType.number,
          defaultPinTheme: base,
          focusedPinTheme: base.copyWith(decoration: base.decoration!.copyWith(border: Border.all(color: Theme.of(context).colorScheme.primary, width: 2))),
          submittedPinTheme: base.copyWith(decoration: base.decoration!.copyWith(color: Theme.of(context).colorScheme.surfaceContainerHighest)),
          onCompleted: (value) => setState(() => _completed = 'Complete: $value'),
        ),
      ),
      const SizedBox(height: 12),
      Text(_completed),
      const SizedBox(height: 18),
      const _Notice('Compare against the existing single TextField in apps/student/lib/features/auth/forgot_password_screen.dart. Verify RTL layout, Arabic-Indic digit normalization, paste, keyboard dismissal and screen-reader labels. SMS autofill is not a primary benefit for a code delivered by email.'),
    ]);
  }
}

class AudioWaveformComparison extends StatefulWidget {
  const AudioWaveformComparison({super.key});
  @override
  State<AudioWaveformComparison> createState() => _AudioWaveformComparisonState();
}

class _AudioWaveformComparisonState extends State<AudioWaveformComparison> {
  final _controller = PlayerController();
  String _status = 'Choose a local audio file. The package extracts a waveform for playback.';
  bool _loaded = false;
  bool _playing = false;

  Future<void> _pickAudio() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.audio);
    final path = result?.files.single.path;
    if (path == null) return;
    setState(() { _loaded = false; _status = 'Extracting waveform…'; });
    try {
      await _controller.preparePlayer(path: path, shouldExtractWaveform: true, noOfSamples: 120);
      if (!mounted) return;
      setState(() { _loaded = true; _status = 'Waveform ready: ${File(path).uri.pathSegments.last}'; });
    } catch (error) {
      if (mounted) setState(() => _status = 'Waveform preparation failed: $error');
    }
  }

  Future<void> _toggle() async {
    if (!_loaded) return;
    try {
      if (_playing) {
        await _controller.pausePlayer();
      } else {
        await _controller.startPlayer();
      }
      if (mounted) setState(() => _playing = !_playing);
    } catch (error) {
      if (mounted) setState(() => _status = 'Playback failed: $error');
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        OutlinedButton.icon(onPressed: _pickAudio, icon: const Icon(Icons.audio_file_outlined), label: const Text('Choose audio file')),
        const SizedBox(height: 12),
        Text(_status),
        if (_loaded) ...[
          const SizedBox(height: 18),
          AudioFileWaveforms(controller: _controller, size: Size(MediaQuery.sizeOf(context).width - 40, 90)),
          const SizedBox(height: 8),
          FilledButton.icon(onPressed: _toggle, icon: Icon(_playing ? Icons.pause : Icons.play_arrow), label: Text(_playing ? 'Pause' : 'Play')),
        ],
        const SizedBox(height: 16),
        const _Notice('The production Eino flow records speech and sends it to STT; it does not currently expose reusable voice-message playback. This package would add value only if Eino gains audio previews/messages. Compare against a custom live amplitude bar using the existing record package before adopting it.'),
      ]);
}

class LottieComparison extends StatelessWidget {
  const LottieComparison({super.key});
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        const Text('A small local JSON animation sample.'),
        const SizedBox(height: 16),
        SizedBox(height: 180, child: Lottie.asset('assets/celebration.json', repeat: true)),
        const _Notice('Compare with current custom Flutter animations (Eino orb/face, download button, route transitions and feedback). Keep Lottie only for complex brand/celebration animations that would otherwise require more code. Count every JSON asset in the installed/download size.'),
      ]);
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(12)),
        child: Padding(padding: const EdgeInsets.all(12), child: Text(text)),
      );
}
