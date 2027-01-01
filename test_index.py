import tempfile
import subprocess
from pathlib import Path

with tempfile.TemporaryDirectory() as root:
    wanted = ["one.EPUB", "folder/Việt.pdf", "Three.cbz", "Text.txt"]
    skipped = ["dictionaries/a.epub", "x.sdr/tag.txt", "pillowd_34_crash_test.txt",
               "KPPMainAppV2_1_crash_test.txt", ".hidden.txt", "Indexer_Dump_1.txt"]
    for name in wanted + skipped:
        file = Path(root, name)
        file.parent.mkdir(exist_ok=True)
        file.write_text("sample")
    Path(root, "loop").symlink_to(root)
    data = subprocess.check_output(["build/index", root])
    assert set(data.decode().strip("\0").split("\0")) == {str(Path(root, n)) for n in wanted}
    print("Indexer passed")
