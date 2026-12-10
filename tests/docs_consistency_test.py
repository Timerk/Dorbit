"""Check current protocol documentation and repository-local Markdown links."""
import posixpath
import re
import subprocess
import unittest
from functools import cache
from pathlib import Path, PurePosixPath
from urllib.parse import unquote, urlsplit


ROOT = Path(__file__).resolve().parents[1]
NETWORK_SCHEMA = re.compile(r"(?m)^\s*const NETWORK_SCHEMA\s*:\s*int\s*=\s*(\d+)\b")
SCHEMA_NUMBER = r"network[\s-]+schema[\s-]*(?:(?:is|version)\s*|[:=]\s*)?(\d+)\b"
CURRENT_SCHEMA = re.compile(
    rf"(?<!then-)\bcurrent\s+(?:{SCHEMA_NUMBER}|build\s*\(\s*{SCHEMA_NUMBER})"
    rf"|{SCHEMA_NUMBER}\s+is\s+(?:the\s+)?current\b"
    r"|\bnetwork[\s-]+schema\s*(?:is|[:=])\s*(\d+)\b",
    re.IGNORECASE,
)

# Inline links and images, and reference definitions. Angle-bracket destinations
# may contain spaces. Bare destinations may contain balanced parentheses.
DESTINATION = r"<([^>\n]+)>|((?:\\.|[^\s()\\]|\((?:\\.|[^()\\])*\))+)"
TITLE = r"""(?:\s+(?:"[^"\n]*"|'[^'\n]*'|\([^)\n]*\)))?"""
LINK = re.compile(
    rf"(?<!\\)\[(?:\\.|[^\[\]\\]|\[[^\[\]\n]*\])*\]\(\s*(?:{DESTINATION}){TITLE}\s*\)"
    rf"|^ {{0,3}}\[[^]\n]+\]:[ \t]*(?:\n[ \t]*)?(?:{DESTINATION}){TITLE}[ \t]*$",
    re.MULTILINE,
)
FENCE = re.compile(r"^[ \t]*(`{3,}|~{3,})(.*)$")
CODE_SPAN = re.compile(r"(?<!`)(`+)(?!`).*?(?<!`)\1(?!`)", re.DOTALL)
ATX_HEADING = re.compile(r"^ {0,3}#{1,6}\s+(.+?)\s*#*\s*$")
SETEXT_UNDERLINE = re.compile(r"^ {0,3}(?:=+|-+)\s*$")


def markdown_source(path):
    """Keep source line numbers while ignoring HTML comments and fenced code."""
    content = (ROOT / path).read_text(encoding="utf-8")
    content = re.sub(r"<!--.*?-->", lambda match: "\n" * match[0].count("\n"), content, flags=re.DOTALL)
    lines = []
    fence = None
    for line in content.splitlines():
        marker = FENCE.match(line)
        if fence:
            if marker and marker[1].startswith(fence) and not marker[2].strip():
                fence = None
            lines.append("")
        elif marker:
            fence = marker[1]
            lines.append("")
        else:
            lines.append(line)
    return "\n".join(lines)


@cache
def markdown_anchors(path):
    source = markdown_source(path)
    anchors = set(re.findall(r"""<(?:a|h[1-6])\b[^>]*\b(?:name|id)=["']([^"']+)["']""", source))
    duplicate_counts = {}
    previous_line = ""
    for line in source.splitlines():
        atx = ATX_HEADING.match(line)
        heading = atx[1] if atx else ""
        if SETEXT_UNDERLINE.fullmatch(line) and previous_line and not ATX_HEADING.match(previous_line):
            heading = previous_line
        previous_line = line
        if heading:
            heading = re.sub(r"\[([^]]+)\]\([^)]+\)|<[^>]+>", r"\1", heading)
            slug = re.sub(r"[^\w -]", "", heading.strip().lower()).replace(" ", "-")
            anchor = slug
            while anchor in anchors:
                duplicate_counts[slug] = duplicate_counts.get(slug, 0) + 1
                anchor = f"{slug}-{duplicate_counts[slug]}"
            anchors.add(anchor)
    return anchors


class DocsConsistencyTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        paths = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT)
        cls.files = {PurePosixPath(path) for path in paths.decode("utf-8").split("\0") if path}
        cls.markdown = sorted(path for path in cls.files if path.suffix.lower() == ".md")

    def test_current_network_schema(self):
        script = (ROOT / "scripts/flight_session.gd").read_text(encoding="utf-8")
        versions = NETWORK_SCHEMA.findall(script)
        self.assertEqual(len(versions), 1, "Expected one NETWORK_SCHEMA constant in FlightSession")

        readme = markdown_source(PurePosixPath("README.md"))
        compatibility = re.search(r"(?ms)^### Current compatibility\n(.*?)(?=^#{1,3} |\Z)", readme)
        self.assertIsNotNone(compatibility, "README.md needs a Current compatibility section")
        self.assertIn("FlightSession.NETWORK_SCHEMA", compatibility[1])
        self.assertEqual(len(list(CURRENT_SCHEMA.finditer(re.sub(r"[*_`]", "", compatibility[1])))), 1)
        for path in self.markdown:
            if path != PurePosixPath("README.md") and path.parent != PurePosixPath("docs"):
                continue
            source = re.sub(r"[*_`]", "", markdown_source(path))
            for claim in CURRENT_SCHEMA.finditer(source):
                version = next(value for value in claim.groups() if value is not None)
                line = source.count("\n", 0, claim.start()) + 1
                with self.subTest(path=f"{path}:{line}"):
                    self.assertEqual(version, versions[0], claim[0])

    def test_relative_markdown_links(self):
        # A sparse CI checkout has all Markdown sources, but the index also
        # records linked images, scripts and directories outside that checkout.
        targets = self.files | {parent for path in self.files for parent in path.parents}
        for path in self.markdown:
            source = CODE_SPAN.sub(
                lambda match: re.sub(r"[^\n]", " ", match[0]), markdown_source(path)
            )
            for link in LINK.finditer(source):
                destination = next(part for part in link.groups() if part is not None)
                url = urlsplit(re.sub(r"\\([\\()[\] ])", r"\1", destination))
                if url.scheme or url.netloc:
                    continue
                local_path = unquote(url.path)
                if local_path.startswith("/"):
                    target = PurePosixPath(posixpath.normpath(local_path[1:]))
                elif local_path:
                    target = PurePosixPath(posixpath.normpath(path.parent / local_path))
                else:
                    target = path
                line = source.count("\n", 0, link.start()) + 1
                with self.subTest(path=f"{path}:{line}", link=destination):
                    if target not in targets:
                        self.fail(f"Missing tracked target: {target}")
                    if url.fragment and target in self.files and target.suffix.lower() == ".md":
                        self.assertIn(unquote(url.fragment), markdown_anchors(target), f"Missing anchor in {target}")


if __name__ == "__main__":
    unittest.main()
