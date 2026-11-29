import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui/theme/app_colors.dart';

/// Chats hub se open hone wala professional Information & Help popup.
/// ID prefix caller se aata hai (MatrixSession.userId) — hardcode nahi.
Future<void> showAppInfoDialog(BuildContext context, {required String userId}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Information',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 260),
    transitionBuilder: (ctx, animation, _, child) {
      final curve = CurvedAnimation(parent: animation, curve: Curves.easeOutBack);
      return FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: curve, child: child),
      );
    },
    pageBuilder: (ctx, _, __) => Dialog(
      insetPadding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: AppInfoBody(userId: userId),
      ),
    ),
  );
}

String appInfoLocalpart(String userId) =>
    userId.replaceFirst('@', '').split(':').first;

/// Info ka body — dialog aur bottom-nav ke Info tab dono isi ko use karte hain.
/// `showClose` false ho to close button nahi (tab ke andar pop na ho).
class AppInfoBody extends StatelessWidget {
  final String userId;
  final bool showClose;
  const AppInfoBody({required this.userId, this.showClose = true});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ac = context.appColors;
    final id = appInfoLocalpart(userId);
    final shownId = id.isEmpty ? '—' : id;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Header — dark green / mint gradient.
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [cs.primaryContainer, cs.secondaryContainer],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 18),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: cs.onPrimaryContainer.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.info_outline_rounded,
                        color: cs.onPrimaryContainer, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Jaat WiFi',
                            style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: cs.onPrimaryContainer)),
                        Text('Information & Help',
                            style: TextStyle(
                                fontSize: 12,
                                color: cs.onPrimaryContainer
                                    .withValues(alpha: .78))),
                      ],
                    ),
                  ),
                  if (showClose)
                    IconButton(
                      tooltip: 'Band karein',
                      icon: Icon(Icons.close_rounded,
                          color: cs.onPrimaryContainer),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                ],
              ),
            ),
          ),
        ),

        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Personal ID card.
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: .6)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.badge_outlined,
                              size: 17, color: cs.primary),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text('Your Personal ID',
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onSurface)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SelectableText(shownId,
                          style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              color: cs.primary,
                              letterSpacing: .4)),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: id.isEmpty
                              ? null
                              : () async {
                                  await Clipboard.setData(
                                      ClipboardData(text: id));
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content:
                                            Text('ID Copied Successfully!'),
                                        duration: Duration(seconds: 2),
                                      ),
                                    );
                                  }
                                },
                          icon: const Icon(Icons.copy_all_rounded, size: 18),
                          label: const Text('Copy ID'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(42),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),
                _sectionTitle(
                    icon: Icons.menu_book_rounded,
                    title: 'How to Use Jaat WiFi',
                    cs: cs),

                const SizedBox(height: 10),
                _stepCard(
                  icon: Icons.wifi_rounded,
                  title: 'Step 1 – Connect to Jaat WiFi',
                  body: 'Both users must be connected to the same Jaat WiFi '
                      'network.',
                  cs: cs,
                  ac: ac,
                ),
                _stepCard(
                  icon: Icons.person_add_alt_1_rounded,
                  title: 'Step 2 – Add Your Friend',
                  body: 'Ask your friend for their Personal ID. Enter that ID '
                      'in the Add Friend section and tap Add.',
                  cs: cs,
                  ac: ac,
                ),
                _stepCard(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: 'Step 3 – Start Chatting',
                  body: 'Once your friend is added, you can send text messages '
                      'and voice messages.',
                  cs: cs,
                  ac: ac,
                ),
                _stepCard(
                  icon: Icons.airplanemode_inactive_rounded,
                  title: 'Step 4 – No Internet Required',
                  body: 'Chat with friends over the local Jaat WiFi network '
                      'without requiring an internet connection.',
                  cs: cs,
                  ac: ac,
                ),

                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer.withValues(alpha: .45),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: cs.primary.withValues(alpha: .35)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lightbulb_outline_rounded,
                          size: 19, color: cs.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Important Tip',
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: cs.onSurface)),
                            const SizedBox(height: 5),
                            Text(
                              'Both devices must be connected to the same Jaat '
                              'WiFi network. An internet connection is not '
                              'required for local chatting, provided the local '
                              'chat server and network are active.',
                              style: TextStyle(
                                  fontSize: 11.8,
                                  height: 1.45,
                                  color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),
                Column(
                  children: [
                    Text('JAAT WIFI',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.2,
                        color: cs.primary)),
                    const SizedBox(height: 3),
                    Text('Simple, Fast & Local Communication.',
                    style: TextStyle(
                        fontSize: 11.5, color: cs.onSurfaceVariant)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle({
    required IconData icon,
    required String title,
    required ColorScheme cs,
  }) =>
      Row(
        children: [
          Icon(icon, size: 18, color: cs.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(title,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: cs.onSurface)),
          ),
        ],
      );

  Widget _stepCard({
    required IconData icon,
    required String title,
    required String body,
    required ColorScheme cs,
    required AppColors ac,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: cs.secondaryContainer.withValues(alpha: .55),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 18, color: cs.primary),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 12.8,
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface)),
                  const SizedBox(height: 3),
                  Text(body,
                      style: TextStyle(
                          fontSize: 11.6,
                          height: 1.4,
                          color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      );
}
