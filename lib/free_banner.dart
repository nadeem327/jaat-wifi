import 'package:flutter/material.dart';

import 'api.dart';
import 'ui_state.dart';

/// Free 500MB ka banner — poori UI `uiStateOf()` se banti hai.
/// paid / offline / unknown par kuch nahi (SizedBox.shrink).
class FreeBanner extends StatelessWidget {
  final AppData d;
  final bool freeBusy;
  final VoidCallback? onCollect;

  /// Peak hours (free MB band) par card tap -> admin chat kholne ke liye.
  final VoidCallback? onChat;
  const FreeBanner(
      {super.key,
      required this.d,
      this.freeBusy = false,
      this.onCollect,
      this.onChat});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final us = uiStateOf(d);
    if (us != UiState.freeActive &&
        us != UiState.freeDone &&
        us != UiState.noneExpired) {
      return const SizedBox.shrink();
    }
    final f = d.free;
    final st = (f['st'] ?? 'none') as String;
    final used = ((f['used'] ?? 0) as num).toDouble();
    final limit = ((f['limit'] ?? 524288000) as num).toDouble();
    final left = ((f['left'] ?? 0) as num).toInt();
    final mb = (used / 1048576).round();
    final limMb = (limit / 1048576).round();
    final pct = limit > 0 ? (used / limit).clamp(0.0, 1.0) : 0.0;
    final totalDays = ((f['total_days'] ?? 0) as num).toInt();
    final todayCol = f['today_collected'] == true;
    // Peak hours (shaam 5 - raat 10:30): free MB band.
    final isPeak = (f['reason'] ?? '') == 'peak';

    final low = us == UiState.freeActive && pct >= 0.9;
    final warn = us == UiState.freeDone || low;
    final bg = warn ? cs.errorContainer : cs.primaryContainer;
    final fg = warn ? cs.onErrorContainer : cs.onPrimaryContainer;

    String sub;
    Widget? trailing;
    if (us == UiState.freeActive) {
      sub = low
          ? '⚠ Free data khatam hone wala hai — $mb / $limMb MB'
          : 'Free user · Aaj collect: haan · Total $totalDays din';
    } else if (us == UiState.freeDone) {
      // Peak hours (shaam 5 - raat 10:30) -> free MB band, admin se rabta karein.
      if (isPeak) {
        sub =
            'Peak hours mein free MB unavailable hai — please admin se rabta karein (chat mein)';
        trailing = _miniBtn('Admin se chat', cs, freeBusy ? null : onChat);
      } else {
        // exact text (collect ka koi button nahi)
        sub = 'You have collected today free quota.';
      }
    } else {
      sub = (st == 'none' && !todayCol)
          ? 'Aaj collect: nahi — 500MB free data'
          : (todayCol
              ? 'Aaj collect: haan · Total $totalDays din'
              : 'Aaj collect: nahi — 500MB free data');
      trailing = _miniBtn('Collect 500MB', cs, freeBusy ? null : onCollect);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: (us == UiState.noneExpired && !freeBusy)
              ? onCollect
              : (isPeak ? onChat : null),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: cs.primary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.card_giftcard_rounded,
                      color: cs.onPrimary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Free 500MB Daily',
                          style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: fg)),
                      const SizedBox(height: 2),
                      Text(sub, style: TextStyle(fontSize: 12, color: fg)),
                      if (us == UiState.freeActive) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: pct,
                            minHeight: 6,
                            backgroundColor: fg.withValues(alpha: .15),
                            valueColor: AlwaysStoppedAnimation(
                                warn ? cs.error : cs.primary),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 10),
                  trailing,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniBtn(String t, ColorScheme cs, VoidCallback? onTap) {
    return Material(
      color: onTap == null ? cs.primary.withValues(alpha: .5) : cs.primary,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Text(t,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: cs.onPrimary)),
        ),
      ),
    );
  }
}