import 'package:flutter/services.dart';

/// Native `openApk` returns a bool. Keeping the cast here (not `int?`)
/// prevents `type 'bool' is not a subtype of type 'int?' in type cast`.
Future<bool> openApkForInstall(MethodChannel channel, String path) async {
  // PlatformException (install fail / permission) aur MissingPluginException
  // (method register nahi) dono nigal jao — warna update button par
  // unhandled exception aata hai aur user ko kuch samajh nahi aata.
  try {
    final result = await channel.invokeMethod<bool>('openApk', {'path': path});
    return result ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
