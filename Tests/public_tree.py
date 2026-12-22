"""Block local state, common credential formats, and mutable action references."""
import re
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parents[1]
tracked = subprocess.check_output(
    ["git", "ls-files", "-z"], cwd=root
).decode().split("\0")
private_suffixes = {".db", ".sqlite", ".jsonl", ".sock", ".p12", ".pem", ".key", ".zip"}
private_names = {"activity.json", ".ds_store", ".env", "auth.json", "credentials.json"}
credential_patterns = [
    re.compile(rb"(?m)^-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----"),
    re.compile(rb"\b(?:gh[pousr]_[A-Za-z0-9]{24,}|github_pat_[A-Za-z0-9_]{32,})\b"),
    re.compile(rb"\bsk-(?:proj-)?[A-Za-z0-9_-]{24,}\b"),
    re.compile(rb"\bAKIA[A-Z0-9]{16}\b"),
    re.compile(rb"\b(?:/Users/|/private/var/folders/)[A-Za-z0-9_.-]+/"),
]
text_suffixes = {".swift", ".md", ".txt", ".yml", ".yaml", ".json", ".sh", ".py", ".js", ".html", ".plist"}
bad = []
for name in filter(None, tracked):
    file = root / name
    parts = {part.lower() for part in Path(name).parts}
    lower = file.name.lower()
    if (parts & private_names or lower.startswith(".env.") or
            file.suffix.lower() in private_suffixes or
            any(part.endswith(".app") for part in parts) or file.is_symlink()):
        bad.append(f"Local or generated file is tracked: {name}")
        continue
    if file.suffix in text_suffixes and file != Path(__file__).resolve():
        data = file.read_bytes()
        if any(pattern.search(data) for pattern in credential_patterns):
            bad.append(f"Review a credential or local path pattern in {name}")
    if name.startswith(".github/workflows/"):
        for action in re.findall(r"(?m)^\s*(?:-\s*)?uses:\s*(\S+)", file.read_text()):
            if not re.fullmatch(r"[\w./-]+@[a-f0-9]{40}", action):
                bad.append(f"Action requires a pinned commit in {name}")
if not any(tracked):
    raise SystemExit("No source files are tracked.")
if bad:
    raise SystemExit("\n".join(bad))
print("PASS tracked files, credential patterns and immutable workflow references")
