import 'package:ao3downloader_mobile/src/markdown/from_html/html_markdown.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('details become a quote under a bold title', () {
    final converted = HtmlMarkdown(picture: (src) => src, link: (href) => href).convert(
      '<details><summary>Spoiler</summary><p>Hidden</p><p id="x">More</p></details>',
    );
    expect(converted.markdown.trim(), '> **Spoiler**\n>\n> Hidden\n>\n> More');
    expect(converted.markdown.split('\n')[converted.anchors['x']!], '> More');
  });
}
