import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';
import 'ui/theme/app_colors.dart';

/// Remediation UI — jab koi masla ho to kholo. Apne aap masla detect karta hai
/// (AppData se) aur tarteeb war dikhata hai:
///   1) diagnosis  2) primary action  3) guided steps
///   4) live details  5) admin contact  6) advanced
class RemediationScreen extends StatelessWidget {
  const RemediationScreen({
    super.key,
    required this.data,
    this.onCollect,
    this.onContactAdmin,
    this.onReconnect,
  });

  /// Live data — har refresh par diagnosis khud badalti hai.
  final ValueListenable<AppData?> data;
  final VoidCallback? onCollect;
  final VoidCallback? onContactAdmin;
  final VoidCallback? onReconnect;

  _Issue _issue(AppData? dd) {
    if (dd == null) return _Issue.unknown;
    if (dd.net == 0) return _Issue.provider;
    if (dd.conn == 'offline') return _Issue.wifi;
    if (dd.state == 'expired') return _Issue.expired;
    final st = (dd.free['st'] ?? 'none') as String;
    if (st == 'done') return _Issue.freeDone;
    if ((dd.free['reason'] ?? '') == 'peak') return _Issue.peak;
    if (st == 'none') return _Issue.freeAvailable;
    if (st == 'active') return _Issue.ok;
    return _Issue.unknown;
  }

  Color _issueColor(ColorScheme cs, _Issue i) {
    switch (i) {
      case _Issue.ok:
        return cs.primary;
      case _Issue.wifi:
      case _Issue.provider:
      case _Issue.expired:
      case _Issue.freeDone:
        return cs.error;
      case _Issue.peak:
        return cs.tertiary;
      case _Issue.freeAvailable:
        return cs.primary;
      case _Issue.unknown:
        return cs.onSurfaceVariant;
    }
  }

  VoidCallback? _actionTap(_Issue i) {
    switch (i.kind) {
      case _ActionKind.collect:
        return onCollect;
      case _ActionKind.chat:
        return onContactAdmin;
      case _ActionKind.reconnect:
        return onReconnect;
      case _ActionKind.none:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
        ),
        title: const Text('Remediation'),
      ),
      body: SafeArea(
        child: ValueListenableBuilder<AppData?>(
          valueListenable: data,
          builder: (context, d, _) {
            final issue = _issue(d);
            final actionTap = _actionTap(issue);
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _diagCard(context, issue),
                const SizedBox(height: 12),
                if (actionTap != null) ...[
                  _primaryAction(context, issue, actionTap),
                  const SizedBox(height: 12),
                ],
                _stepsCard(context, issue),
                const SizedBox(height: 12),
                _detailsCard(context, cs, d),
                const SizedBox(height: 12),
                _contactCard(context, cs),
                const SizedBox(height: 12),
                _advancedCard(context, cs),
              ],
            );
          },
        ),
      ),
    );
  }

  // ---- 1. diagnosis ----
  Widget _diagCard(BuildContext context, _Issue issue) {
    final cs = Theme.of(context).colorScheme;
    final c = _issueColor(cs, issue);
    return _card(
      context,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.withValues(alpha: .15),
              shape: BoxShape.circle,
            ),
            child: Icon(issue.icon, color: c, size: 30),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(issue.title,
                    style: jsty(size: 17, weight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(issue.sub,
                    style: jsty(size: 12.5, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- 2. primary action ----
  Widget _primaryAction(
      BuildContext context, _Issue issue, VoidCallback actionTap) {
    final cs = Theme.of(context).colorScheme;
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Bunyaadi Hal',
              style: jsty(size: 13, weight: FontWeight.w800)),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: actionTap,
              icon: Icon(issue.actionIcon!, size: 20),
              label: Text(issue.action!,
                  style: jsty(size: 14, weight: FontWeight.w800)),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(issue.hint,
              style: jsty(size: 11.5, color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }

  // ---- 3. guided steps ----
  Widget _stepsCard(BuildContext context, _Issue issue) {
    final cs = Theme.of(context).colorScheme;
    final steps = issue.steps;
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Rehnumai (Steps)',
              style: jsty(size: 13, weight: FontWeight.w800)),
          const SizedBox(height: 12),
          for (var i = 0; i < steps.length; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Text('${i + 1}',
                      style: jsty(
                          size: 12,
                          weight: FontWeight.w800,
                          color: cs.onSecondaryContainer)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(steps[i],
                      style: jsty(size: 13, color: cs.onSurface)),
                ),
              ],
            ),
            if (i != steps.length - 1) const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  // ---- 4. live details ----
  Widget _detailsCard(BuildContext context, ColorScheme cs, AppData? d) {
    final rows = <(String, String)>[
      ('Naam', d?.name ?? '—'),
      ('MAC', d?.mac ?? '—'),
      ('Conn', d?.conn ?? '—'),
      ('State', d?.state ?? '—'),
      ('Free.st', (d?.free['st'] ?? '—').toString()),
      ('Net', d?.net?.toString() ?? '—'),
      ('Stale', d?.stale?.toString() ?? '—'),
    ];
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Mojooda Haalat (Details)',
              style: jsty(size: 13, weight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (final (k, v) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(k,
                      style: jsty(
                          size: 12,
                          weight: FontWeight.w600,
                          color: cs.onSurfaceVariant)),
                  Text(v, style: jsty(size: 12, color: cs.onSurface)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ---- 5. admin contact ----
  Widget _contactCard(BuildContext context, ColorScheme cs) {
    final ac = context.appColors;
    return _card(
      context,
      child: Row(
        children: [
          Icon(Icons.support_agent_rounded, color: ac.success, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Text('Sab naakam ho to Admin se rabta karein',
                style: jsty(size: 13, color: cs.onSurface)),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: onContactAdmin,
            icon: const Icon(Icons.chat_bubble_rounded, size: 16),
            label: const Text('Chat'),
          ),
        ],
      ),
    );
  }

  // ---- 6. advanced ----
  Widget _advancedCard(BuildContext context, ColorScheme cs) {
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Azeed / Advanced',
              style: jsty(size: 13, weight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(
            'Halaat dobara check karne ke liye refresh dabayein. '
            'Diagnostics (qrlog) khud-ba-khud server tak jati hai.',
            style: jsty(size: 11.5, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onReconnect,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Dobara check karein'),
          ),
        ],
      ),
    );
  }

  Widget _card(BuildContext context, {required Widget child}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: .5)),
      ),
      child: child,
    );
  }
}

/// Primary action kis tarah ka hai — isi se callback resolve hota hai.
enum _ActionKind { none, collect, chat, reconnect }

/// Masla — har ek ka title, sub, icon, action, hint aur steps.
enum _Issue {
  unknown(
    title: 'Halaat naqabil-e-mushahida',
    sub: 'Abhi data nahi aya — refresh karein',
    icon: Icons.help_outline_rounded,
    steps: ['Refresh dabayein', 'WiFi check karein'],
  ),
  wifi(
    title: 'WiFi se jude nahi',
    sub: 'JAAT WiFi se connect hona zaroori hai',
    icon: Icons.wifi_off_rounded,
    kind: _ActionKind.reconnect,
    action: 'WiFi se judein',
    actionIcon: Icons.wifi_rounded,
    hint: 'Settings -> WiFi -> "JAAT" select karein',
    steps: [
      'WiFi on karein',
      'JAAT WiFi network select karein',
      'Portal/login page kholein',
      'Dobara check karein',
    ],
  ),
  provider(
    title: 'Internet Provider ka masla',
    sub: 'Admin ki taraf se nahi — line/ISP ki wajah se',
    icon: Icons.network_check_rounded,
    kind: _ActionKind.reconnect,
    action: 'Dobara koshish',
    actionIcon: Icons.refresh_rounded,
    hint: 'Router restart ya provider line check karein',
    steps: [
      'Router (192.168.20.1) restart karein',
      'Provider ki line check karein',
      'Admin se rabta karein',
    ],
  ),
  expired(
    title: 'Key khatam ho gayi',
    sub: 'Naya key / renewal zaroori hai',
    icon: Icons.key_off_rounded,
    kind: _ActionKind.chat,
    action: 'Admin se chat',
    actionIcon: Icons.chat_bubble_rounded,
    hint: 'Admin naya key jari karega',
    steps: ['Admin se chat karein', 'Naya key lein', 'Dobara login karein'],
  ),
  freeDone(
    title: 'Aaj ka free 500MB khatam',
    sub: 'Aaj ka quota use ho gaya — kal phir',
    icon: Icons.task_alt_rounded,
    kind: _ActionKind.chat,
    action: 'Admin se chat',
    actionIcon: Icons.chat_bubble_rounded,
    hint: 'Quota subah 12 bajay reset hota hai',
    steps: [
      'Aaj ka quota khatam — kal phir aayein',
      'Aur data chahiye to Admin se rabta',
    ],
  ),
  peak(
    title: 'Peak hours — free data band',
    sub: 'Shaam 5 se raat 10:30 free MB unavailable',
    icon: Icons.schedule_rounded,
    kind: _ActionKind.chat,
    action: 'Admin se chat',
    actionIcon: Icons.chat_bubble_rounded,
    hint: 'Raat 10:30 ke baad collect kar sakte hain',
    steps: ['Raat 10:30 baad wapas aayein', 'Uske baad Collect karein'],
  ),
  freeAvailable(
    title: 'Free 500MB milne ko tayar',
    sub: 'Aaj collect nahi kiya — abhi le sakte hain',
    icon: Icons.card_giftcard_rounded,
    kind: _ActionKind.collect,
    action: '500MB Collect karein',
    actionIcon: Icons.add_rounded,
    hint: 'Collect dabate hi quota active ho jata hai',
    steps: [
      'WiFi se judein',
      'Collect 500MB dabayein',
      '2 second ruk kar status check karein',
    ],
  ),
  ok(
    title: 'Sab theek hai',
    sub: 'Free data active — connect ho',
    icon: Icons.check_circle_rounded,
    steps: ['Free data chalu hai', 'Maze karein'],
  );

  const _Issue({
    required this.title,
    required this.sub,
    required this.icon,
    this.kind = _ActionKind.none,
    this.action,
    this.actionIcon,
    this.hint = '',
    required this.steps,
  });

  final String title;
  final String sub;
  final IconData icon;
  final _ActionKind kind;
  final String? action;
  final IconData? actionIcon;
  final String hint;
  final List<String> steps;
}
