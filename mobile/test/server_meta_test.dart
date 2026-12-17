import 'package:ao3downloader_mobile/data/models/server_meta.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sample = <String, dynamic>{
    'version': '0.1.0',
    'host': '0.0.0.0',
    'port': 8000,
    'data_dir': '/tmp/data',
    'downloads_dir': '/tmp/data/downloads',
    'bulk_limit': 50,
    'bulk_max': 200,
    'bulk_collect_max': 10000,
    'concurrency': 2,
    'job_workers': 2,
    'min_interval': 5,
    'timeout': 30.0,
    'retries': 2,
    'user_agent': 'AO3Downloader/0.1',
    'default_formats': ['html'],
    'formats': ['html', 'epub', 'pdf', 'mobi', 'azw3'],
    'ratings': [
      {'id': '13', 'name': 'Explicit'},
    ],
    'warnings': [
      {'id': '16', 'name': 'No Archive Warnings Apply'},
    ],
    'categories': [
      {'id': '23', 'name': 'M/M'},
    ],
    'languages': [
      {'code': 'en', 'name': 'English'},
    ],
    'sort_columns': [
      {'value': '_score', 'label': 'Best Match'},
    ],
    'sort_directions': [
      {'value': 'desc', 'label': 'Descending'},
    ],
  };

  test('parses server metadata', () {
    final meta = ServerMeta.fromJson(sample);
    expect(meta.version, '0.1.0');
    expect(meta.port, 8000);
    expect(meta.minInterval, 5.0);
    expect(meta.timeout, 30.0);
    expect(meta.formats, ['html', 'epub', 'pdf', 'mobi', 'azw3']);
    expect(meta.ratings.single.id, '13');
    expect(meta.ratings.single.name, 'Explicit');
    expect(meta.languages.single.code, 'en');
    expect(meta.sortColumns.single.value, '_score');
    expect(meta.fromCache, isFalse);
    expect(meta.asCached().fromCache, isTrue);
  });

  test('tolerates missing fields', () {
    final meta = ServerMeta.fromJson(const {});
    expect(meta.version, '');
    expect(meta.formats, isEmpty);
    expect(meta.ratings, isEmpty);
    expect(meta.port, 0);
  });
}
