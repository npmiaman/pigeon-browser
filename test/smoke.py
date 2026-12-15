"""After an install: the code is the compiled build (no source), every module loads, the dashboard's country list works,
and one agent opens a visible Pigeon Browser window (never headless), loads a page and closes.
Run with the installed Python:  python -I test/smoke.py   (PIGEON_DIR: the install, default ~/Pigeon)"""
import importlib
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(os.environ.get("PIGEON_DIR") or Path.home() / "Pigeon")
sys.path.insert(0, str(ROOT))

source = [p.name for p in (ROOT / "pigeon_browser").rglob("*") if p.suffix in (".py", ".pyi", ".pyc", ".c")]
assert not source, f"source code was installed: {source}"

for m in ("agent", "camoufox", "cards", "claude_cli", "firefox", "human", "mcp_server", "page", "pigeon", "pointer", "session"):
    importlib.import_module(f"pigeon_browser.{m}")
assert "__compiled__" in dir(sys.modules["pigeon_browser.session"]), "pigeon_browser is not the compiled build"
print("compiled modules load, no source installed")

out = subprocess.run([sys.executable, "-c", "import sys; from pigeon_browser.session import main; sys.exit(main(sys.argv[1:]))", "countries"], cwd=ROOT, capture_output=True, text=True, timeout=300)
assert out.returncode == 0, out.stderr[-2000:]
assert len(json.loads(out.stdout.strip().splitlines()[-1])) > 10
print("country list works")

from pigeon_browser import open_profile

agent = Path(tempfile.mkdtemp()) / "ci-agent"
with open_profile(agent, log=lambda m: print("[pigeon]", m)) as ctx:
    page = ctx.pages[0] if ctx.pages else ctx.new_page()
    page.goto("https://example.com", timeout=90_000)
    title = page.title()
    print("page title:", title)
    assert "Example" in title, title
print("agent window opened, loaded a page and closed")
