"""Enforce repository size and authoring-art policies on staged files."""

from pathlib import Path, PurePosixPath
import re
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[1]
DOC_IMAGE_MAX_BYTES = 1_500_000
TRACKED_FILE_MAX_BYTES = 50_000_000
DOC_IMAGE_EXTENSIONS = {
    ".apng", ".avif", ".bmp", ".dds", ".exr", ".gif", ".hdr", ".heic", ".heif",
    ".ico", ".jpeg", ".jpg", ".jxl", ".ktx", ".ktx2", ".png", ".pnm", ".psd",
    ".svg", ".svgz", ".tga", ".tif", ".tiff", ".webp",
}

# Each exception is capped at its current size to retain pixel-exact references.
DOC_IMAGE_SIZE_EXCEPTIONS = {
    "docs/asset-budgets-2026-10-19/station-gate.webp": 2_394_510,  # Texture comparison
    "docs/menu-design/skylab-station-concept.webp": 1_645_348,  # Approved concept
}
# Add a reason and a byte ceiling for any approved repository-wide exception.
TRACKED_FILE_SIZE_EXCEPTIONS = {}


def tracked_file_sizes(root):
    entries = subprocess.check_output(["git", "ls-files", "--stage", "-z"], cwd=root)
    paths = []
    object_ids = []
    for entry in entries.split(b"\0")[:-1]:
        metadata, path = entry.split(b"\t", 1)
        mode, object_id, _ = metadata.split()
        if mode == b"160000":
            continue  # Submodule entries point to commits, not file blobs.
        paths.append(path.decode("utf-8", errors="backslashreplace"))
        object_ids.append(object_id)

    # Read uncompressed Git blob sizes in one batch without opening the files.
    sizes = subprocess.check_output(
        ["git", "cat-file", "--batch-check=%(objectsize)"],
        input=b"".join(object_id + b"\n" for object_id in object_ids),
        cwd=root,
    )
    return zip(paths, map(int, sizes.splitlines()), strict=True)


TEST_PARENT = re.compile(r'^extends\s+"res://(tests/[^"]+)"', re.M)
TEST_ROOT = re.compile(r"^extends\s+(SceneTree|MainLoop)\b", re.M)


def unguarded_test_entry_points(root):
    """Godot test scripts whose inheritance chain never calls TestProfile.guard.

    Tests save settings, HUD layouts and pilot files under user://, so an entry
    point without the guard can overwrite the developer's real profile.
    """
    sources = {
        path.relative_to(root).as_posix(): path.read_text(encoding="utf-8-sig")
        for path in sorted((root / "tests").glob("*.gd"))
    }

    def chain(path):
        while path in sources:
            yield path
            parent = TEST_PARENT.search(sources[path])
            path = parent.group(1) if parent else None

    unguarded = []
    for path in sources:
        ancestors = list(chain(path))
        if not TEST_ROOT.search(sources[ancestors[-1]]):
            continue  # A helper resource, not a script Godot runs with --script.
        if not any("TestProfile.guard(" in sources[ancestor] for ancestor in ancestors):
            unguarded.append(path)
    return unguarded


class RepoHygieneTest(unittest.TestCase):
    def test_godot_tests_refuse_the_real_profile(self):
        unguarded = unguarded_test_entry_points(ROOT)
        if unguarded:
            self.fail(
                "\nCall TestProfile.guard(self) first in _initialize, or extend a guarded test:\n"
                + "\n".join(unguarded)
            )

    def test_tracked_files_follow_art_and_size_policies(self):
        violations = []
        for path, size in tracked_file_sizes(ROOT):
            lower_path = path.lower()
            extension = PurePosixPath(lower_path).suffix
            if lower_path.startswith("art/") or lower_path.endswith((".blend", ".blend1")):
                violations.append(f"{path}: move authoring art to the local art archive")

            if lower_path.startswith("docs/") and extension in DOC_IMAGE_EXTENSIONS:
                max_image_size = DOC_IMAGE_SIZE_EXCEPTIONS.get(path, DOC_IMAGE_MAX_BYTES)
                if size > max_image_size:
                    violations.append(
                        f"{path}: compress the {size:,}-byte image to {max_image_size:,} bytes or less"
                    )

            max_size = TRACKED_FILE_SIZE_EXCEPTIONS.get(path, TRACKED_FILE_MAX_BYTES)
            if size > max_size:
                violations.append(f"{path}: {size:,} bytes exceeds the {max_size:,}-byte file limit")

        if violations:
            self.fail("\n" + "\n".join(violations))
