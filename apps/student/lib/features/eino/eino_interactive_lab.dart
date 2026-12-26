import 'package:material_ui/material_ui.dart';

/// Lightweight educational visualizations. These are demonstrations, not design tools.
class EinoInteractiveLab extends StatefulWidget {
  const EinoInteractiveLab({super.key});

  @override
  State<EinoInteractiveLab> createState() => _EinoInteractiveLabState();
}

class _EinoInteractiveLabState extends State<EinoInteractiveLab> {
  int _tab = 0;
  double _a = 1;
  double _b = 0;
  double _c = -2;
  double _r1 = 100;
  double _r2 = 200;
  double _load = 10;
  bool _parallel = false;

  double get _equivalentResistance => _parallel
      ? (_r1 + _r2 == 0 ? 0 : _r1 * _r2 / (_r1 + _r2))
      : _r1 + _r2;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      child: SizedBox(
        width: 620,
        height: 620,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 8),
            child: Row(children: [
              const Expanded(child: Text('المختبر التفاعلي', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
              IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, icon: Icon(Icons.show_chart), label: Text('المنحنيات')),
                ButtonSegment(value: 1, icon: Icon(Icons.electrical_services), label: Text('الدوائر')),
                ButtonSegment(value: 2, icon: Icon(Icons.account_tree_outlined), label: Text('الجمالون')),
              ],
              selected: {_tab},
              onSelectionChanged: (v) => setState(() => _tab = v.first),
            ),
          ),
          Expanded(child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: _panel(colors))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
            child: Text('محاكاة تعليمية مبسطة؛ لا تستخدم النتائج لاعتماد تصميم أو تنفيذ هندسي حقيقي.', style: TextStyle(color: colors.error, fontSize: 11)),
          ),
        ]),
      ),
    );
  }

  Widget _panel(ColorScheme colors) {
    if (_tab == 0) return _graphPanel();
    if (_tab == 1) return _circuitPanel();
    return _trussPanel();
  }

  Widget _graphPanel() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Text('الدالة التربيعية:  y = ax² + bx + c', style: TextStyle(fontWeight: FontWeight.w700)),
    const SizedBox(height: 8),
    SizedBox(height: 250, child: CustomPaint(painter: _GraphPainter(a: _a, b: _b, c: _c), child: const SizedBox.expand())),
    _slider('a', _a, -3, 3, (v) => setState(() => _a = v)),
    _slider('b', _b, -5, 5, (v) => setState(() => _b = v)),
    _slider('c', _c, -5, 5, (v) => setState(() => _c = v)),
    const Text('حرّك المعاملات لمشاهدة تغير المنحنى مباشرة. المحاور بوحدات تعليمية افتراضية.'),
  ]);

  Widget _circuitPanel() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Text('محاكاة مقاومتين مع مصدر جهد مثالي 12V', style: TextStyle(fontWeight: FontWeight.w700)),
    SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(_parallel ? 'توصيل على التوازي' : 'توصيل على التوالي'), value: _parallel, onChanged: (v) => setState(() => _parallel = v)),
    SizedBox(height: 190, child: CustomPaint(painter: _CircuitPainter(parallel: _parallel), child: const SizedBox.expand())),
    _slider('R₁ (Ω)', _r1, 10, 500, (v) => setState(() => _r1 = v)),
    _slider('R₂ (Ω)', _r2, 10, 500, (v) => setState(() => _r2 = v)),
    Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('المقاومة المكافئة: ${_equivalentResistance.toStringAsFixed(2)} Ω', style: const TextStyle(fontWeight: FontWeight.w800)),
      Text('التيار الكلي التقريبي: ${(12 / _equivalentResistance).toStringAsFixed(3)} A'),
      Text(_parallel ? 'القانون: 1/R = 1/R₁ + 1/R₂' : 'القانون: R = R₁ + R₂'),
    ]))),
  ]);

  Widget _trussPanel() {
    final reaction = _load / 2;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('جمالون مثلثي تعليمي بحمل رأسي متماثل في المنتصف', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      const SizedBox(height: 240, child: CustomPaint(painter: _TrussPainter(), child: SizedBox.expand())),
      _slider('الحمل المركزي (kN)', _load, 1, 40, (v) => setState(() => _load = v)),
      Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('رد الفعل عند A: ${reaction.toStringAsFixed(2)} kN'),
        Text('رد الفعل عند B: ${reaction.toStringAsFixed(2)} kN'),
        const Text('ΣFy = 0  ⇒  RA + RB = P'),
        const Text('بسبب التماثل: RA = RB = P/2'),
      ]))),
      const Text('هذا النموذج يعرض اتزاناً عاماً فقط؛ لا يحسب قوى الأعضاء أو الانبعاج أو الوصلات.'),
    ]);
  }

  Widget _slider(String label, double value, double min, double max, ValueChanged<double> onChanged) => Row(children: [
    SizedBox(width: 74, child: Text(label, style: const TextStyle(fontSize: 12))),
    Expanded(child: Slider(value: value.clamp(min, max), min: min, max: max, onChanged: onChanged)),
    SizedBox(width: 48, child: Text(value.toStringAsFixed(1), textAlign: TextAlign.end, style: const TextStyle(fontSize: 12))),
  ]);
}

class _GraphPainter extends CustomPainter {
  const _GraphPainter({required this.a, required this.b, required this.c});
  final double a, b, c;
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = Colors.grey.withValues(alpha: .25)..strokeWidth = 1;
    final axis = Paint()..color = Colors.grey..strokeWidth = 1.5;
    for (var i = 0; i <= 10; i++) {
      final x = size.width * i / 10, y = size.height * i / 10;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final origin = Offset(size.width / 2, size.height / 2);
    canvas.drawLine(Offset(0, origin.dy), Offset(size.width, origin.dy), axis);
    canvas.drawLine(Offset(origin.dx, 0), Offset(origin.dx, size.height), axis);
    final path = Path();
    for (var i = 0; i <= 240; i++) {
      final x = -5 + 10 * i / 240;
      final y = (a * x * x + b * x + c).clamp(-8, 8);
      final point = Offset(size.width * (x + 5) / 10, size.height * (.5 - y / 16));
      if (i == 0) { path.moveTo(point.dx, point.dy); } else { path.lineTo(point.dx, point.dy); }
    }
    canvas.drawPath(path, Paint()..color = Colors.teal..strokeWidth = 2.8..style = PaintingStyle.stroke);
  }
  @override
  bool shouldRepaint(covariant _GraphPainter old) => old.a != a || old.b != b || old.c != c;
}

class _CircuitPainter extends CustomPainter {
  const _CircuitPainter({required this.parallel});
  final bool parallel;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.teal..strokeWidth = 3..style = PaintingStyle.stroke;
    final text = TextPainter(textDirection: TextDirection.ltr, textAlign: TextAlign.center);
    void label(String value, Offset at) { text.text = TextSpan(text: value, style: const TextStyle(color: Colors.teal, fontSize: 12, fontWeight: FontWeight.bold)); text.layout(); text.paint(canvas, at - Offset(text.width / 2, text.height / 2)); }
    final left = size.width * .12, right = size.width * .88, top = 25.0, bottom = size.height - 25;
    canvas.drawLine(Offset(left, top), Offset(right, top), p);
    canvas.drawLine(Offset(left, bottom), Offset(right, bottom), p);
    canvas.drawLine(Offset(left, top), Offset(left, size.height * .42), p);
    canvas.drawLine(Offset(left, size.height * .58), Offset(left, bottom), p);
    canvas.drawLine(Offset(left - 9, size.height * .45), Offset(left + 9, size.height * .45), p);
    canvas.drawLine(Offset(left - 9, size.height * .55), Offset(left + 9, size.height * .55), p);
    label('12V', Offset(left - 18, size.height * .5));
    if (!parallel) {
      final x1 = size.width * .42, x2 = size.width * .67;
      canvas.drawLine(Offset(left, top), Offset(x1 - 28, top), p); canvas.drawRect(Rect.fromCenter(center: Offset(x1, top), width: 56, height: 24), p); label('R₁', Offset(x1, top));
      canvas.drawLine(Offset(x1 + 28, top), Offset(x2 - 28, top), p); canvas.drawRect(Rect.fromCenter(center: Offset(x2, top), width: 56, height: 24), p); label('R₂', Offset(x2, top)); canvas.drawLine(Offset(x2 + 28, top), Offset(right, top), p);
    } else {
      final branch1 = size.width * .43, branch2 = size.width * .70;
      canvas.drawLine(Offset(left, top), Offset(right, top), p);
      canvas.drawLine(Offset(left, bottom), Offset(right, bottom), p);
      for (final branch in [branch1, branch2]) {
        canvas.drawLine(Offset(branch, top), Offset(branch, size.height * .38), p);
        canvas.drawRect(Rect.fromCenter(center: Offset(branch, size.height * .5), width: 58, height: 24), p);
        canvas.drawLine(Offset(branch, size.height * .62), Offset(branch, bottom), p);
      }
      label('R₁', Offset(branch1, size.height * .5));
      label('R₂', Offset(branch2, size.height * .5));
    }
  }
  @override
  bool shouldRepaint(covariant _CircuitPainter old) => old.parallel != parallel;
}

class _TrussPainter extends CustomPainter {
  const _TrussPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final member = Paint()..color = Colors.teal..strokeWidth = 3;
    final support = Paint()..color = Colors.orange..style = PaintingStyle.fill;
    final a = Offset(size.width * .12, size.height * .78), b = Offset(size.width * .88, size.height * .78), c = Offset(size.width * .5, size.height * .18);
    canvas.drawLine(a, b, member); canvas.drawLine(a, c, member); canvas.drawLine(c, b, member);
    canvas.drawLine(c, Offset(c.dx, c.dy - 38), Paint()..color = Colors.red..strokeWidth = 3);
    canvas.drawLine(Offset(c.dx - 8, c.dy - 24), Offset(c.dx, c.dy - 38), Paint()..color = Colors.red..strokeWidth = 3);
    canvas.drawLine(Offset(c.dx + 8, c.dy - 24), Offset(c.dx, c.dy - 38), Paint()..color = Colors.red..strokeWidth = 3);
    canvas.drawCircle(a, 7, support); canvas.drawCircle(b, 7, support); canvas.drawCircle(c, 6, support);
    final tp = TextPainter(textDirection: TextDirection.rtl);
    void label(String s, Offset p) { tp.text = TextSpan(text: s, style: const TextStyle(color: Colors.teal, fontSize: 13, fontWeight: FontWeight.bold)); tp.layout(); tp.paint(canvas, p); }
    label('A', a + const Offset(-4, 12)); label('B', b + const Offset(-4, 12)); label('P', c + const Offset(12, -38));
  }
  @override
  bool shouldRepaint(covariant _TrussPainter old) => false;
}
