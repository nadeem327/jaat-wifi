/// Progress fraction for the in-app OTA download.
///
/// Returns `null` when the server did not send a usable Content-Length:
/// the UI must then show an indeterminate bar plus downloaded MB instead of
/// a percentage that never moves off 0%.
double? downloadProgress(int received, int total) {
  if (total <= 0) return null;
  if (received <= 0) return 0.0;
  return (received / total).clamp(0.0, 1.0).toDouble();
}

/// A previously downloaded APK for this version can be reused for a retry —
/// no need to download 38 MB again when the installer simply failed to open.
bool shouldReuseDownloadedApk(bool exists, int length) =>
    exists && length > 1024 * 1024;

String cachedApkName(int ver) => 'jaat-update-$ver.apk';

bool isCachedApkName(String name) =>
    RegExp(r'^jaat-update-\d+\.apk$').hasMatch(name);
