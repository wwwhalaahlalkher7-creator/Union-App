import 'package:material_ui/material_ui.dart';
import 'package:showcaseview/showcaseview.dart';
import '../../shared/widgets/eino_tour_targets.dart';

import '../../core/localization/app_localizations.dart';
import '../../shared/widgets/app_card.dart';
import '../../shared/utils/engineering_calculations.dart';
import '../../core/di/app_dependencies.dart';
import '../../shared/widgets/trinex_refresh.dart';

part 'unit_converter_tab.dart';
part 'resistor_calculator_tab.dart';
part 'engineering_references_tab.dart';
part 'specialty_tools_tab.dart';

class ToolsScreen extends StatefulWidget {
  const ToolsScreen({super.key});

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController = TabController(length: 4, vsync: this);

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tabs = TabBar(
      controller: _tabController,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      tabs: [
        Tab(icon: const Icon(Icons.straighten_rounded), text: l10n.t('unitConverter')),
        Tab(icon: const Icon(Icons.palette_outlined), text: l10n.t('resistorCalculator')),
        Tab(icon: const Icon(Icons.menu_book_rounded), text: l10n.t('engineeringReferences')),
        Tab(icon: const Icon(Icons.school_outlined), text: l10n.t('specialtyTools')),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.t('toolsTitle')),
        bottom: PreferredSize(
          preferredSize: tabs.preferredSize,
          child: Showcase(
            key: einoToolsTabsKey,
            title: 'اختيار الأداة',
            description: 'اختر نوع الأداة الهندسية من علامات التبويب.',
            child: tabs,
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          _UnitConverterTab(),
          _ResistorCalculatorTab(),
          _EngineeringReferencesTab(),
          _SpecialtyToolsTab(),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------
// 1. Unit Converter Tab
// -------------------------------------------------------------
