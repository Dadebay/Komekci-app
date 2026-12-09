import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/localization/language_provider.dart';
import '../../../core/theme/app_theme_tokens.dart';
import 'instruction_library_screen.dart';

class InstructionHelpFab extends StatefulWidget {
  const InstructionHelpFab({super.key});
  @override
  State<InstructionHelpFab> createState() => _InstructionHelpFabState();
}

class _InstructionHelpFabState extends State<InstructionHelpFab> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final language = context.watch<LanguageProvider>().language;
    return Semantics(
      button: true,
      label: AppStrings.guideTitle.select(language),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => const InstructionLibraryScreen(),
          ),
        ),
        child: AnimatedScale(
          scale: _pressed ? .91 : 1,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 150),
          curve: Curves.easeOutBack,
          child: Container(
            width: 58,
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.button,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: tokens.button.withValues(alpha: .23),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: HugeIcon(
              icon: HugeIcons.strokeRoundedHelpCircle,
              color: tokens.buttonText,
              size: 27,
            ),
          ),
        ),
      ),
    );
  }
}
