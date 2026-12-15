"""After an install: every module loads, the dashboard's country list works, and one agent opens a visible Pigeon Browser
window (never headless), loads a page and closes. Run with the installed Python:  python -I test/smoke.py"""
import importlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path.home() / "Pigeon"
sys.path.insert(0, str(ROOT))

for m in ("agent", "camoufox", "cards", "claude_cli", "firefox", "human", "mcp_server", "page", "pigeon", "pointer", "session"):
    importlib.import_module(f"pigeon_browser.{m}")
print("modules load")

out = subprocess.run([sys.executable, "-m", "pigeon_browser.session", "countries"], cwd=ROOT, capture_output=True, text=True, timeout=300)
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
