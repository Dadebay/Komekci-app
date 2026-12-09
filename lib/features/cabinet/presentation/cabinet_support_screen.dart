part of '../../../app/komekci_app.dart';

class SupportScreen extends StatelessWidget {
  const SupportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>().language;
    final tokens = context.appTokens;
    final supportContact = context.watch<AppSettingsProvider>().supportContact;
    final contact = context.watch<AppSettingsProvider>().contact;
    final unreadCount = context.watch<SupportUnreadProvider>().count;
    final contactRows = _configuredContactRows(context, contact);
    final hasContact = supportContact.isNotEmpty || contactRows.isNotEmpty;
    return Scaffold(
      backgroundColor: tokens.surface,
      appBar: CabinetAppBar(title: AppStrings.profileHelp.select(language)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          children: [
            _ContactRow(
              icon: Icons.auto_stories_outlined,
              featured: true,
              title: AppStrings.guideTitle.select(language),
              value: '',
              titleMaxLines: 1,
              showTrailing: false,
              onTap: () => Navigator.push(
                context,
                pageRoute(const InstructionLibraryScreen()),
              ),
            ),
            const SizedBox(height: 10),
            _ContactRow(
              icon: Icons.chat_bubble_outline,
              title: AppStrings.cabinetContactSupport.select(language),
              value: supportContact,
              badgeCount: unreadCount,
              onTap: () =>
                  Navigator.push(context, pageRoute(const SupportChatScreen())),
            ),
            ...contactRows,
            if (!hasContact)
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: tokens.surfaceElevated,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _softLine(tokens)),
                ),
                child: Row(
                  children: [
                    AppIcon(Icons.info_outline, color: tokens.accent, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        AppStrings.cabinetContactDetailsAreNotAvailable.select(
                          language,
                        ),
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 18),
            _ContactRow(
              icon: Icons.info_outline,
              title: AppStrings.profileAboutUs.select(language),
              value: '',
              onTap: () =>
                  Navigator.push(context, pageRoute(const AboutScreen())),
            ),
          ],
        ),
      ),
    );
  }
}
