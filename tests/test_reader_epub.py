from __future__ import annotations

import base64
import io
import zipfile
from pathlib import Path

from lxml import etree

from ao3downloader.ao3.book import parse_ao3_html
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
    assert book.fandoms == ["Example Fandom", "Other Fandom"]
    assert book.summary == "A summary of the first work. Second paragraph."
    assert len(book.chapters) == 1
    assert "Summary" in book.intro_html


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
        assert "OEBPS/text/title.xhtml" in names
        assert "OEBPS/text/chapter-01.xhtml" in names
        assert "OEBPS/text/chapter-02.xhtml" in names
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
        assert "<dc:source>https://archiveofourown.org/works/9001</dc:source>" in opf
        assert "urn:uuid:" in opf and "dcterms:modified" in opf
        assert 'property="belongs-to-collection" id="series">Test Saga</meta>' in opf
        assert 'property="group-position">2</meta>' in opf
        assert 'properties="nav"' in opf
        assert 'media-type="image/png"' in opf
        # Stable identifier across rebuilds.
        data2 = build_epub_bytes(book, work_id=9001, language="en", fetcher=fetch)
        with zipfile.ZipFile(io.BytesIO(data2)) as archive2:
            opf2 = archive2.read("OEBPS/content.opf").decode("utf-8")
        id1 = opf.split("<dc:identifier", 1)[1].split("</dc:identifier>", 1)[0]
        id2 = opf2.split("<dc:identifier", 1)[1].split("</dc:identifier>", 1)[0]
        assert id1 == id2

        nav = archive.read("OEBPS/nav.xhtml").decode("utf-8")
        parse_xml(nav)
        assert 'href="text/title.xhtml"' in nav
        assert 'href="text/chapter-01.xhtml"' in nav
        assert "Chapter 1: Start" in nav and "Chapter 2: Finish" in nav

        title = archive.read("OEBPS/text/title.xhtml").decode("utf-8")
        assert "Test Work" in title and "Author One" in title
        assert "Short summary." in title and "Work notes here." in title
        assert "Test Saga" in title and "Test Fandom" in title

        first = archive.read("OEBPS/text/chapter-01.xhtml").decode("utf-8")
        parse_xml(first)
        assert "Chapter 1: Start" in first
        assert "Chapter notes" not in first  # heading already carries the title
        assert "First chapter note." in first
        assert "First line." in first
        assert "End note text." in first
        assert 'src="../images/image-' in first
        assert 'href="#endnotes1"' in first
        assert "data:image" not in first
        assert "alert(" not in first and "onclick" not in first
        assert 'href="https://example.org/out"' in first

        second = archive.read("OEBPS/text/chapter-02.xhtml").decode("utf-8")
        parse_xml(second)
        assert "Final chapter text" in second
        assert "Work end note." in second
        assert "Inspired Work" in second
        # A link into the first chapter points at that file and its anchor.
        assert 'href="chapter-01.xhtml#endnotes1"' in second
        # Both images are embedded in chapter files.
        assert second.count("../images/image-") == 1


def test_build_epub_without_fetcher_drops_remote_image_but_keeps_data_image():
    book = parse_ao3_html(fixture(), work_id=9001)
    data = build_epub_bytes(book, work_id=9001, language="en", fetcher=None)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        names = archive.namelist()
        images = [name for name in names if name.startswith("OEBPS/images/")]
        assert len(images) == 1
        second = archive.read("OEBPS/text/chapter-02.xhtml").decode("utf-8")
        assert "Remote pixel" not in second
        assert "example.org/pixel.png" not in second


def test_build_epub_single_chapter_has_no_separate_title_page():
    book = parse_ao3_html(fixture(), work_id=9001)
    book.chapters = book.chapters[:1]
    data = build_epub_bytes(book, work_id=9001, language="en", fetcher=None)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        names = archive.namelist()
        assert "OEBPS/text/title.xhtml" not in names
        assert "OEBPS/text/chapter-01.xhtml" in names
        chapter = archive.read("OEBPS/text/chapter-01.xhtml").decode("utf-8")
        assert "Short summary." in chapter
        assert "Work notes here." in chapter
        assert "First line." in chapter
        nav = archive.read("OEBPS/nav.xhtml").decode("utf-8")
        assert nav.count("<li>") == 1
