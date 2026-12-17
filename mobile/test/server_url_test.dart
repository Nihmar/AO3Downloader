import 'package:ao3downloader_mobile/core/server_url.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ServerUrl.normalize', () {
    test('adds http and strips trailing slash', () {
      expect(ServerUrl.normalize('100.64.0.2:8000/'), 'http://100.64.0.2:8000');
      expect(ServerUrl.normalize('  192.168.1.5:8000  '), 'http://192.168.1.5:8000');
    });

    test('keeps https and normalizes path', () {
      expect(
        ServerUrl.normalize('HTTPS://Example.com:8443/ao3///'),
        'https://example.com:8443/ao3',
      );
    });

    test('removes query and fragment', () {
      expect(
        ServerUrl.normalize('http://100.64.0.2:8000/?x=1#/settings'),
        'http://100.64.0.2:8000',
      );
    });

    test('rejects empty, unsupported schemes, and missing hosts', () {
      expect(() => ServerUrl.normalize('  '), throwsFormatException);
      expect(() => ServerUrl.normalize('ftp://example.com'), throwsFormatException);
      expect(() => ServerUrl.normalize('http://'), throwsFormatException);
      expect(() => ServerUrl.normalize('http://user:pass@example.com:8000'), throwsFormatException);
    });

    test('tryNormalize returns null for invalid input', () {
      expect(ServerUrl.tryNormalize('ftp://bad'), isNull);
      expect(ServerUrl.tryNormalize('100.64.0.2:8000'), 'http://100.64.0.2:8000');
    });
  });
}
