import 'dart:io';

import 'package:genkit/genkit.dart';
import 'package:genkit_google_genai/genkit_google_genai.dart';
import 'package:schemantic/schemantic.dart';

part 'eino_genkit_lab.g.dart';

@Schema()
abstract class $AppGuideInput {
  @Field(description: 'A supported Union-App destination key: home, schedule, materials, downloads, media, student, notifications, tools, market, xp, more, settings, account-settings.')
  String get destination;
}

@Schema()
abstract class $EngineeringInput {
  @Field(description: 'Force in newtons.')
  double get force;
  @Field(description: 'Mass in kilograms; must be greater than zero.')
  double get mass;
}

Future<void> main() async {
  if (Platform.environment['GEMINI_API_KEY']?.trim().isNotEmpty != true) {
    stderr.writeln('Set GEMINI_API_KEY in your local environment. Never commit it.');
    exitCode = 2;
    return;
  }

  final ai = Genkit(plugins: [googleAI()]);
  final destinations = <String, String>{
    'home': 'الرئيسية',
    'schedule': 'الجدول الدراسي',
    'materials': 'المواد الدراسية',
    'downloads': 'التنزيلات',
    'media': 'الأخبار والإنجازات والفعاليات',
    'student': 'ملف الطالب',
    'notifications': 'الإشعارات',
    'tools': 'الأدوات الهندسية',
    'market': 'السوق',
    'xp': 'نقاط الخبرة',
    'more': 'المزيد',
    'settings': 'الإعدادات',
    'account-settings': 'إعدادات الحساب',
  };

  ai.defineTool(
    name: 'getAppGuide',
    description: 'Look up the exact supported destination and explain what it is used for. Do not invent destinations.',
    inputSchema: AppGuideInput.$schema,
    fn: (input, _) async {
      final title = destinations[input.destination];
      if (title == null) {
        return 'Unsupported destination. Available keys: ${destinations.keys.join(', ')}';
      }
      return 'destination=${input.destination}; title=$title';
    },
  );

  ai.defineTool(
    name: 'calculateAcceleration',
    description: 'Calculate acceleration using Newton second law a = F / m. Use only when force and mass are known.',
    inputSchema: EngineeringInput.$schema,
    fn: (input, _) async {
      if (input.mass <= 0 || input.mass > 1000000 || input.force.abs() > 1000000000) {
        throw ArgumentError('Inputs are outside the permitted range.');
      }
      return 'التسارع = ${input.force / input.mass} m/s²';
    },
  );

  stdout.writeln('Genkit Dart experiment. Type a request; type exit to quit.');
  while (true) {
    stdout.write('\nYou> ');
    final prompt = stdin.readLineSync();
    if (prompt == null || prompt.trim().toLowerCase() == 'exit') break;
    if (prompt.trim().isEmpty) continue;

    try {
      final response = await ai.generate(
        model: googleAI.gemini('gemini-flash-latest'),
        prompt: [
          'You are the Union-App Genkit learning experiment.',
          'Use getAppGuide for questions about app destinations.',
          'Use calculateAcceleration for Newton second law calculations.',
          'Never claim that this CLI can navigate or mutate the real mobile app.',
          'Never ask for or expose student passwords, tokens, or private account data.',
          'User request: $prompt',
        ].join('\n'),
        toolNames: ['getAppGuide', 'calculateAcceleration'],
      );
      stdout.writeln('\nEino/Genkit> ${response.text}');
    } catch (error) {
      stderr.writeln('Genkit error: $error');
    }
  }
}
