from __future__ import annotations

import base64
import io
import zipfile
from pathlib import Path

from lxml import etree

from ao3downloader.ao3.book import parse_ao3_html, sanitize_html_fragment
from ao3downloader.library.epub import build_epub_bytes

FIXTURES = Path(__file__).parent / "fixtures"
PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl2nWQAAAAASUVORK5CYII="
)


def fixture() -> str:
    return (FIXTURES / "ao3_download.html").read_text(encoding="utf-8")


def parse_xml(text: str):
    parser = etree.XMLParser(resolve_entities=False, no_network=True, recover=False)
    return etree.fromstring(text.encode("utf-8"), parser=parser)


def test_parse_ao3_download_metadata_chapters_notes_and_sanitizing():
    book = parse_ao3_html(fixture(), work_id=9001)
    assert book.profile == "ao3"
    assert book.title == "Test Work"
    assert book.authors == ["Author One", "Author Two"]
    assert book.source == "https://archiveofourown.org/works/9001"
    assert book.language == "en"
    assert book.language_name == "English"
    assert book.rating == ["Teen And Up Audiences"]
    assert book.warnings == ["No Archive Warnings Apply"]
    assert book.categories == ["F/M", "Gen"]
    assert book.fandoms == ["Test Fandom"]
    assert book.relationships == ["Alpha & Beta"]
    assert book.characters == ["Alpha", "Beta"]
    assert book.additional_tags == ["Fluff", "Found Family"]
    assert book.series == "Test Saga" and book.series_index == 2
    assert book.published == "2025-01-02"
    assert book.updated == "2025-01-05"
    assert book.words == 1234
    assert book.summary == "Short summary."

    assert "Summary" in book.intro_html and "Short summary." in book.intro_html
    assert "Work notes here." in book.intro_html
    assert "Sequel" in book.intro_html
    assert 'href="https://archiveofourown.org/works/9002"' in book.intro_html

    assert [chapter.title for chapter in book.chapters] == [
        "Chapter 1: Start",
        "Chapter 2: Finish",
    ]
    first = book.chapters[0].html
    assert "**" not in first
    assert "<strong>Chapter Notes</strong>" in first
    assert "First chapter note." in first
    assert "First line." in first and "Second line" in first
    assert "<em>emphasis</em>" in first
    assert 'id="endnotes1"' in first
    assert "<strong>Chapter End Notes</strong>" in first
    assert "End note text." in first
    assert 'src="data:image/png;base64,' in first
    assert 'href="#endnotes1"' in first
    assert 'href="https://example.org/out"' in first
    # Notes above the chapter text, endnotes below it.
    assert first.index("First chapter note.") < first.index("First line.")
    assert first.index("First line.") < first.index("End note text.")
    # Dropped link line and sanitized dangerous markup.
    assert "See the end of the chapter" not in first
    assert "alert(" not in first
    assert "script" not in first.lower()
    assert "onclick" not in first
    assert "onerror" not in first
    assert "toc-heading" not in first

    second = book.chapters[1].html
    assert "Final chapter text" in second
    assert "Work end note." in second
    assert "Inspired Work" in second
    assert "Please drop by the Archive" not in second
    assert 'src="https://example.org/pixel.png"' in second


def test_reader_links_get_new_tab_attributes():
    book = parse_ao3_html(fixture(), work_id=9001, reader_links=True)
    first = book.chapters[0].html
    assert 'target="_blank"' in first
    assert 'rel="noopener noreferrer"' in first
    assert 'href="#endnotes1"' in first  # internal anchors are untouched


def test_parse_work_page_fallback():
    work_page = (FIXTURES / "work_page.html").read_text(encoding="utf-8")
    book = parse_ao3_html(
        work_page,
        fallback_title="Fallback Title",
        fallback_authors=["Fallback Author"],
        fallback_language="en",
        work_id=1001,
        reader_links=False,
    )
    assert book.profile == "work_page"
    assert book.title == "The First Work"
    assert book.authors == ["alice", "carol"]
    assert book.rating == ["Explicit"]
    assert book.warnings == ["Graphic Depictions Of Violence"]
    assert book.categories == ["M/M"]
    assert book.fandoms == ["Example Fandom", "Other Fandom"]
    assert book.characters == ["Alice"]
    assert book.relationships == ["A/B"]
    assert book.additional_tags == ["Hurt/Comfort"]
    assert book.language == "en"
    assert book.language_name == "English"
    assert book.published == "2025-12-01"
    assert book.updated == "2025-12-15"
    assert book.words == 12345
    assert book.summary == "A summary of the first work. Second paragraph."
    assert len(book.chapters) == 1
    assert "The First Work" in book.chapters[0].html
    assert "A summary of the first work." in book.chapters[0].html
    assert "Summary" in book.intro_html


def test_parse_work_page_fallback_preserves_chapters_and_single_title():
    html = (
        '<html lang="en"><body>'
        '<h2 class="title heading">Chaptered Work</h2>'
        '<div id="chapters">'
        '<div class="chapter">'
        '<h3 class="title">Chapter 1: One</h3>'
        '<div class="userstuff"><p>Kept <a href="#note">note</a>.</p></div>'
        "</div>"
        '<div class="chapter">'
        '<h3 class="title">Chapter 2: Two</h3>'
        '<div class="userstuff"><p>Second chapter.</p></div>'
        "</div>"
        "</div></body></html>"
    )
    book = parse_ao3_html(
        html, fallback_source="https://archiveofourown.org/works/555", work_id=555
    )
    assert book.profile == "work_page"
    assert [chapter.title for chapter in book.chapters] == [
        "Chapter 1: One",
        "Chapter 2: Two",
    ]
    assert "Kept" in book.chapters[0].html
    assert 'href="#note"' in book.chapters[0].html
    assert "Second chapter." in book.chapters[1].html

    single = parse_ao3_html(
        '<html lang="it"><body>'
        '<h2 class="title heading">Solo</h2>'
        '<div id="chapters"><div class="chapter">'
        '<div class="userstuff"><p>Solo text.</p></div>'
        "</div></div></body></html>",
        work_id=556,
    )
    assert single.chapters[0].title == "Solo"
    assert single.chapters[0].html
    assert "Solo text." in single.chapters[0].html
    assert single.language == "it"


def test_sanitizer_preserves_unwrapped_root_content_and_normalizes_urls():
    assert (
        sanitize_html_fragment("<center>Hello <font color='red'>world</font></center>")
        == "<div>Hello world</div>"
    )
    assert sanitize_html_fragment('<a name="n1"></a>') == '<a id="n1"></a>'
    assert sanitize_html_fragment("<summary>x</summary>") == "<div>x</div>"
    assert (
        sanitize_html_fragment("<body><p>Hi <em>there</em></p></body>")
        == "<p>Hi <em>there</em></p>"
    )
    fragment = sanitize_html_fragment(
        '<p><a href="//example.org/page">Link</a>'
        '<img src="//example.org/pic.png" alt="Pic" /></p>'
        '<p><a href="http://[">Bad</a></p>'
    )
    assert 'href="https://example.org/page"' in fragment
    assert 'src="https://example.org/pic.png"' in fragment
    assert "Bad" in fragment
    assert sanitize_html_fragment("<!DOCTYPE html><p>x</p><!-- comment -->") == "<p>x</p>"


def test_parse_ao3_download_only_splits_on_heading_class():
    html = fixture().replace(
        '<div class="meta" id="endnotes1">',
        '<div class="meta" id="endnotes1">'
        '<blockquote class="userstuff"><h2>Not a chapter</h2></blockquote>',
    )
    book = parse_ao3_html(html, work_id=9001)
    assert [chapter.title for chapter in book.chapters] == [
        "Chapter 1: Start",
        "Chapter 2: Finish",
    ]
    assert "Not a chapter" in book.chapters[0].html


def test_parse_ao3_words_accepts_period_separators():
    book = parse_ao3_html(fixture().replace("Words: 1,234", "Words: 1.234"), work_id=9001)
    assert book.words == 1234


def test_build_epub_structure_metadata_images_and_xhtml():
    book = parse_ao3_html(fixture(), work_id=9001)
    fetched_urls: list[str] = []

    def fetch(url: str):
        fetched_urls.append(url)
        return (PNG + b"remote", "png") if url == "https://example.org/pixel.png" else None

    data = build_epub_bytes(book, work_id=9001, language="en", fetcher=fetch)
    assert fetched_urls == ["https://example.org/pixel.png"]
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        infos = archive.infolist()
        names = [info.filename for info in infos]
        assert names[0] == "mimetype"
        assert infos[0].compress_type == zipfile.ZIP_STORED
        assert archive.read("mimetype") == b"application/epub+zip"
        assert "META-INF/container.xml" in names
        assert "OEBPS/content.opf" in names
        assert "OEBPS/nav.xhtml" in names
        assert "OEBPS/style.css" in names
        assert "OEBPS/fonts.css" in names
        assert archive.read("OEBPS/fonts.css") == b""
        assert "OEBPS/text/note-1.xhtml" in names
        assert "OEBPS/text/note-2.xhtml" in names
        assert "OEBPS/text/note-3.xhtml" in names
        image_names = [name for name in names if name.startswith("OEBPS/images/")]
        assert len(image_names) == 2
        for info in infos:
            if info.filename in image_names:
                assert info.compress_type == zipfile.ZIP_STORED
            if info.filename.endswith((".xhtml", ".opf", ".xml")):
                parse_xml(archive.read(info.filename).decode("utf-8"))

        opf = archive.read("OEBPS/content.opf").decode("utf-8")
        assert "<dc:title>Test Work</dc:title>" in opf
        assert opf.count("<dc:creator>") == 2
        assert "<dc:creator>Author One</dc:creator>" in opf
        assert "<dc:language>en</dc:language>" in opf
        assert "<dc:description>Short summary.</dc:description>" in opf
        assert "<dc:source>" not in opf
        assert "<dc:subject>fluff</dc:subject>" in opf
        assert "<dc:subject>found family</dc:subject>" in opf
        assert "urn:uuid:" in opf and "dcterms:modified" in opf
        assert 'property="belongs-to-collection" id="series">Test Saga</meta>' in opf
        assert 'property="group-position">2</meta>' in opf
        assert 'properties="nav"' in opf
        assert 'media-type="image/png"' in opf
        assert names.index("OEBPS/text/note-3.xhtml") < names.index("OEBPS/style.css")
        # Stable identifier across rebuilds.
        data2 = build_epub_bytes(book, work_id=9001, language="en", fetcher=fetch)
        with zipfile.ZipFile(io.BytesIO(data2)) as archive2:
            opf2 = archive2.read("OEBPS/content.opf").decode("utf-8")
        id1 = opf.split("<dc:identifier", 1)[1].split("</dc:identifier>", 1)[0]
        id2 = opf2.split("<dc:identifier", 1)[1].split("</dc:identifier>", 1)[0]
        assert id1 == id2

        nav = archive.read("OEBPS/nav.xhtml").decode("utf-8")
        parse_xml(nav)
        assert 'href="text/note-1.xhtml"' in nav
        assert 'href="text/note-2.xhtml"' in nav
        assert 'href="text/note-3.xhtml"' in nav
        assert "Test Work" in nav
        assert "Chapter 1: Start" in nav and "Chapter 2: Finish" in nav

        title = archive.read("OEBPS/text/note-1.xhtml").decode("utf-8")
        parse_xml(title)
        assert '<article class="note">' in title
        assert '<h1 id="test-work">Test Work</h1>' in title
        assert "Author One" not in title and "Test Fandom" not in title
        assert "Short summary." in title and "Work notes here." in title

        first = archive.read("OEBPS/text/note-2.xhtml").decode("utf-8")
        parse_xml(first)
        assert '<h2 id="chapter-1">Chapter 1: Start</h2>' in first
        assert "Chapter notes" not in first
        assert "First chapter note." in first
        assert "First line." in first and "Second line" in first
        assert "End note text." in first
        assert 'src="../images/image-' in first
        assert 'href="#endnotes1"' in first
        assert "data:image" not in first
        assert "alert(" not in first and "onclick" not in first
        assert 'href="https://example.org/out"' in first

        second = archive.read("OEBPS/text/note-3.xhtml").decode("utf-8")
        parse_xml(second)
        assert '<h2 id="chapter-2">Chapter 2: Finish</h2>' in second
        assert "Final chapter text" in second
        assert "Work end note." in second
        assert "Inspired Work" in second
        # A link into the first chapter points at that file and its anchor.
        assert 'href="note-2.xhtml#endnotes1"' in second
        # Both images are embedded in chapter files.
        assert second.count("../images/image-") == 1


def test_build_epub_without_fetcher_links_remote_image_and_keeps_data_image():
    book = parse_ao3_html(fixture(), work_id=9001)
    data = build_epub_bytes(book, work_id=9001, language="en", fetcher=None)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        names = archive.namelist()
        images = [name for name in names if name.startswith("OEBPS/images/")]
        assert len(images) == 1
        second = archive.read("OEBPS/text/note-3.xhtml").decode("utf-8")
        assert '<p><a href="https://example.org/pixel.png">Remote pixel</a></p>' in second
        assert "<img" not in second


def test_build_epub_work_without_chapter_headings_is_one_page():
    book = parse_ao3_html(fixture(), work_id=9001)
    book.chapters = book.chapters[:1]
    book.chapters[0].title = book.title
    data = build_epub_bytes(book, work_id=9001, language="en", fetcher=None)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        texts = [name for name in archive.namelist() if name.startswith("OEBPS/text/")]
        assert texts == ["OEBPS/text/note.xhtml"]
        page = archive.read(texts[0]).decode("utf-8")
        parse_xml(page)
        assert page.count("Test Work</h1>") == 1 and "<h2" not in page
        assert page.index("Short summary.") < page.index("First line.")
        assert archive.read("OEBPS/nav.xhtml").decode("utf-8").count("<li>") == 1


def test_build_epub_loose_text_breaks_details_and_blank_paragraphs():
    book = parse_ao3_html(fixture(), work_id=9001)
    book.chapters[0].html = sanitize_html_fragment(
        "<center>*</center>Loose <em>text</em><br>next"
        "<div>One</div><div>Two</div>"
        "<p>\xa0</p><p><em>a<br>b</em></p>"
        "<strong><em>in<span><p>c</p><hr><p>d</p></span></em></strong>"
        "<blockquote>Quoted</blockquote>"
        "<details><summary>Spoiler</summary>Hidden</details>"
        "<ul><li>item</li></ul>"
        '<p><a name="ret"></a><a href="#ret">up</a></p>'
        '<p><a href="https://e.org/x"><img src="https://e.org/i.png"></a></p>'
    )
    data = build_epub_bytes(book, work_id=9001, language="en", fetcher=None)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        page = archive.read("OEBPS/text/note-2.xhtml").decode("utf-8")
    parse_xml(page)
    body = page.split("</h2>\n", 1)[1].split("\n</article>")[0]
    assert body.split("\n") == [
        "<p>*</p>",
        "<p>Loose <em>text</em></p>",
        "<p>next</p>",
        "<p>One</p>",
        "<p>Two</p>",
        "<p><em>a</em></p>",
        "<p><em>b</em></p>",
        "<p><strong><em>in</em></strong></p>",
        "<p><strong><em>c</em></strong></p>",
        "<hr />",
        "<p><strong><em>d</em></strong></p>",
        "<blockquote>",
        "<p>Quoted</p>",
        "</blockquote>",
        "<details><summary>Spoiler</summary><p>Hidden</p></details>",
        "<ul>",
        "<li>item</li>",
        "</ul>",
        '<p><a id="ret"></a><a href="#ret">up</a></p>',
        '<p><a href="https://e.org/x">https://e.org/i.png</a></p>',
    ]


def test_build_epub_single_chapter_keeps_title_note_and_chapter_note():
    book = parse_ao3_html(fixture(), work_id=9001)
    book.chapters = book.chapters[:1]
    data = build_epub_bytes(book, work_id=9001, language="en", fetcher=None)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        names = archive.namelist()
        assert "OEBPS/text/note-1.xhtml" in names
        assert "OEBPS/text/note-2.xhtml" in names
        assert "OEBPS/text/note-3.xhtml" not in names
        title = archive.read("OEBPS/text/note-1.xhtml").decode("utf-8")
        assert "Short summary." in title
        assert "Work notes here." in title
        chapter = archive.read("OEBPS/text/note-2.xhtml").decode("utf-8")
        assert "First line." in chapter
        nav = archive.read("OEBPS/nav.xhtml").decode("utf-8")
        assert nav.count("<li>") == 2


def test_build_epub_rewrites_links_from_and_to_front_matter():
    book = parse_ao3_html(fixture(), work_id=9001)
    book.intro_html = (
        '<p id="intro-anchor"><a href="#endnotes1">Summary link to note</a></p>\n' + book.intro_html
    )
    book.chapters[1].html += '<p><a href="#intro-anchor">Back to intro</a></p>'
    data = build_epub_bytes(book, work_id=9001, language="en", fetcher=None)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        title = archive.read("OEBPS/text/note-1.xhtml").decode("utf-8")
        parse_xml(title)
        assert 'id="intro-anchor"' in title
        assert 'href="note-2.xhtml#endnotes1"' in title
        first = archive.read("OEBPS/text/note-2.xhtml").decode("utf-8")
        parse_xml(first)
        assert 'href="#endnotes1"' in first
        second = archive.read("OEBPS/text/note-3.xhtml").decode("utf-8")
        parse_xml(second)
        assert 'href="note-1.xhtml#intro-anchor"' in second

    single = parse_ao3_html(fixture(), work_id=9001)
    single.chapters = single.chapters[:1]
    single.intro_html = (
        '<p id="intro-anchor"><a href="#endnotes1">Summary link to note</a></p>\n'
        + single.intro_html
    )
    single.chapters[0].html += '<p><a href="#intro-anchor">Back to intro</a></p>'
    data = build_epub_bytes(single, work_id=9001, language="en", fetcher=None)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        title = archive.read("OEBPS/text/note-1.xhtml").decode("utf-8")
        parse_xml(title)
        assert 'href="note-2.xhtml#endnotes1"' in title
        chapter = archive.read("OEBPS/text/note-2.xhtml").decode("utf-8")
        parse_xml(chapter)
        assert 'href="#endnotes1"' in chapter
        assert 'href="note-1.xhtml#intro-anchor"' in chapter


def test_build_epub_strips_xml_illegal_control_characters():
    html = (
        fixture()
        .replace("<h1>Test Work</h1>", "<h1>Test\x01 Work</h1>")
        .replace("Short summary.", "Short\x02 summary.")
        .replace("First line.", "First\x03 line.")
    )
    book = parse_ao3_html(html, work_id=9001)
    data = build_epub_bytes(book, work_id=9001, language="en", fetcher=None)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        for info in archive.infolist():
            if info.filename.endswith((".xhtml", ".opf", ".xml")):
                text = archive.read(info.filename).decode("utf-8")
                assert "\x01" not in text
                assert "\x02" not in text
                assert "\x03" not in text
                parse_xml(text)
        opf = archive.read("OEBPS/content.opf").decode("utf-8")
        assert "<dc:title>Test Work</dc:title>" in opf
        assert "Short summary." in opf
        first = archive.read("OEBPS/text/note-2.xhtml").decode("utf-8")
        assert "First line." in first


def test_build_epub_niman_whitespace_br_quotes_and_empty_anchor_normalization():
    book = parse_ao3_html(fixture(), work_id=9001)
    book.intro_html = ""
    book.chapters = book.chapters[:1]
    book.chapters[0].html = (
        '<h2 id="chapter-1">Chapter 1: Start</h2>'
        '<div class="meta" id="unused-anchor"></div>'
        '<div class="userstuff"><p>"Quoted"  text<br />Next line.</p>'
        '<blockquote class="userstuff"><p>Quote</p></blockquote></div>'
    )
    data = build_epub_bytes(book, work_id=9001, language="en", fetcher=None)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        first = archive.read("OEBPS/text/note-2.xhtml").decode("utf-8")
    assert "<p>&quot;Quoted&quot; text</p>\n<p>Next line.</p>" in first
    assert '<blockquote class="userstuff">\n<p>Quote</p>\n</blockquote>' in first
    assert "<div" not in first and "<span" not in first
    assert "unused-anchor" not in first
