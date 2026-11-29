import 'package:flutter/material.dart';

@immutable
class AppColors extends ThemeExtension<AppColors> {
  final Color success;
  final Color seenTick;
  final Color bannerStart;
  final Color bannerEnd;

  const AppColors({
    required this.success,
    required this.seenTick,
    required this.bannerStart,
    required this.bannerEnd,
  });

  static const dark = AppColors(
    success: Color(0xFF3FE0B0),
    seenTick: Color(0xFF7AA2FF),
    bannerStart: Color(0xFF1A2142),
    bannerEnd: Color(0xFF3A2A66),
  );

  static const light = AppColors(
    success: Color(0xFF0E8F6E),
    seenTick: Color(0xFF5B6BFF),
    bannerStart: Color(0xFFDDE4FF),
    bannerEnd: Color(0xFFE7D6FF),
  );

  @override
  AppColors copyWith({Color? success, Color? seenTick, Color? bannerStart, Color? bannerEnd}) =>
      AppColors(
        success: success ?? this.success,
        seenTick: seenTick ?? this.seenTick,
        bannerStart: bannerStart ?? this.bannerStart,
        bannerEnd: bannerEnd ?? this.bannerEnd,
      );

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      success: Color.lerp(success, other.success, t)!,
      seenTick: Color.lerp(seenTick, other.seenTick, t)!,
      bannerStart: Color.lerp(bannerStart, other.bannerStart, t)!,
      bannerEnd: Color.lerp(bannerEnd, other.bannerEnd, t)!,
    );
  }
}

extension AppColorsX on BuildContext {
  AppColors get appColors => Theme.of(this).extension<AppColors>()!;
}
