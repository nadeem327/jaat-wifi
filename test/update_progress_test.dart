import 'package:flutter_test/flutter_test.dart';

import 'package:exp/update_progress.dart';

void main() {
  group('update download progress', () {
    test('known length gives 0 at start', () {
      expect(downloadProgress(0, 100), 0.0);
    });

    test('known length gives exact ratio', () {
      expect(downloadProgress(25, 100), 0.25);
    });

    test('known length clamps above 100 percent', () {
      expect(downloadProgress(150, 100), 1.0);
    });

    test('unknown or missing length is indeterminate', () {
      expect(downloadProgress(10, -1), isNull);
      expect(downloadProgress(10, 0), isNull);
    });
  });

  group('downloaded APK reuse', () {
    test('missing file is downloaded again', () {
      expect(shouldReuseDownloadedApk(false, 38466877), isFalse);
    });

    test('tiny or truncated file is downloaded again', () {
      expect(shouldReuseDownloadedApk(true, 4096), isFalse);
    });

    test('complete APK is reused for retry', () {
      expect(shouldReuseDownloadedApk(true, 38466877), isTrue);
    });
  });

  group('cached update APK naming', () {
    test('name is versioned', () {
      expect(cachedApkName(2060), 'jaat-update-2060.apk');
    });

    test('only own cache files are matched for cleanup', () {
      expect(isCachedApkName('jaat-update-2060.apk'), isTrue);
      expect(isCachedApkName('other.apk'), isFalse);
      expect(isCachedApkName('jaat-update-2060.apk.bak'), isFalse);
    });
  });
}
