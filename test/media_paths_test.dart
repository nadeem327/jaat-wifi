import 'package:flutter_test/flutter_test.dart';

import 'package:exp/api.dart';

void main() {
  test('mxDownloadPaths tries working client path before fallbacks', () {
    final paths = Api.mxDownloadPaths('http://matrix.lan:8009',
        'mxc://matrix.lan/abcDEF123');
    expect(paths, [
      'http://matrix.lan:8009/_matrix/client/v1/media/download/matrix.lan/abcDEF123',
      'http://matrix.lan:8009/_matrix/media/v3/download/matrix.lan/abcDEF123',
      'http://matrix.lan:8009/_matrix/media/r0/download/matrix.lan/abcDEF123',
    ]);
  });
  test('mxAvatarThumbnailUrl builds working client thumbnail URL', () {
    expect(
      Api.mxAvatarThumbnailUrl('http://matrix.lan:8009',
          'mxc://matrix.lan/avatar123', size: 64),
      'http://matrix.lan:8009/_matrix/client/v1/media/thumbnail/matrix.lan/avatar123?width=64&height=64&method=scale',
    );
    expect(Api.mxAvatarThumbnailUrl('http://matrix.lan:8009', ''), isNull);
  });
  test('mxRedactPath encodes room and event ids', () {
    expect(
      Api.mxRedactPath('!room:matrix.lan', '\$evt;123'),
      '/_matrix/client/v3/rooms/!room%3Amatrix.lan/redact/%24evt%3B123',
    );
  });
}
