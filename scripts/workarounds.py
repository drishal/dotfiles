#!/usr/bin/env python3
"""Report which temporary nixpkgs fixes in workarounds.toml can be removed.

Exit status: 0 nothing to do, 1 something needs attention, 2 a lookup failed.
"""

import json
import re
import shutil
import subprocess
import sys
import tomllib
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
API = "repos/NixOS/nixpkgs"
CHANNEL = "nixos-unstable"


def github(path):
    # gh is authenticated; plain HTTPS works too but is limited to 60 requests an hour.
    if shutil.which("gh"):
        result = subprocess.run(["gh", "api", path], capture_output=True, text=True, timeout=30)
        if result.returncode == 0:
            return json.loads(result.stdout)
    with urllib.request.urlopen(f"https://api.github.com/{path}", timeout=30) as response:
        return json.load(response)


def locked_rev(lock, name):
    return lock["nodes"][lock["nodes"]["root"]["inputs"][name]]["locked"]["rev"]


def has_fix(entry, rev):
    if "fix" in entry:
        # Page 2 leaves out the large file list.
        status = github(f"{API}/compare/{entry['fix']}...{rev}?per_page=1&page=2")["status"]
        return status in ("ahead", "identical")
    return github(f"{API}/commits?path={entry['path']}&sha={rev}&per_page=1")[0]["sha"] != entry["seen"]


def check(name, entry, locked, pin):
    """Return (state, message) for one entry."""
    try:
        if "pr" in entry:
            pull = github(f"{API}/pulls/{entry['pr']}")
            if not pull["merged"]:
                if pull["state"] == "closed":
                    return "REVIEW", f"PR #{entry['pr']} was closed without merging; look for another fix"
                return "WAIT", f"PR #{entry['pr']} is not merged yet"
            entry = {**entry, "fix": pull["merge_commit_sha"]}
        watched = "fix" not in entry
        if entry["kind"] == "pin" and not has_fix(entry, pin):
            return "BROKEN", "the nixpkgs-master pin does not contain this fix; move the pin"
        if has_fix(entry, locked):
            if watched:
                return "REVIEW", f"the package changed in your locked nixpkgs. If it builds unpatched: {entry['undo']}"
            return "REMOVE", entry["undo"]
        if has_fix(entry, CHANNEL):
            return "UPDATE", f"{CHANNEL} has {'a change' if watched else 'the fix'}; run nfu, then check again"
        if watched and has_fix(entry, "master"):
            return "REVIEW", "the package changed on master; if that fixes it, a pin can replace the patch"
    except Exception as error:
        return "UNKNOWN", f"lookup failed: {error}"
    return "WAIT", "nixpkgs has not changed the package yet" if watched else f"not in {CHANNEL} yet"


def nix_code():
    files = [ROOT / "flake.nix", *(ROOT / "NixOS").rglob("*.nix")]
    return "\n".join(re.sub(r"(^|\s)#.*", "", f.read_text(), flags=re.M) for f in files)


def register_problems(entries):
    """Compare the register with what the Nix files really use."""
    code = nix_code()
    used = set(re.findall(r"\bpkgs-master\.([\w-]+)", code))
    for names in re.findall(r"inherit\s*\(pkgs-master\)([^;]*);", code):
        used.update(names.split())
    pins = {name for name, entry in entries.items() if entry["kind"] == "pin"}
    for name in sorted(used - pins):
        yield f"{name} comes from pkgs-master but is not in workarounds.toml"
    for name in sorted(pins - used):
        yield f"{name} is listed as a pin but nothing uses it; delete its entry"
    for name, entry in entries.items():
        if entry["kind"] == "patch" and entry["marker"] not in (ROOT / entry["file"]).read_text():
            yield f"{name} is listed as a patch but {entry['file']} no longer has it; delete its entry"


def main():
    entries = tomllib.loads((ROOT / "workarounds.toml").read_text())
    lock = json.loads((ROOT / "flake.lock").read_text())
    locked = locked_rev(lock, "nixpkgs")
    pin = locked_rev(lock, "nixpkgs-master") if "nixpkgs-master" in lock["nodes"]["root"]["inputs"] else None

    with ThreadPoolExecutor(8) as pool:
        results = list(pool.map(lambda item: check(*item, locked, pin), entries.items()))
    problems = list(register_problems(entries))

    print(f"Temporary nixpkgs fixes (locked {locked[:8]}, pin {pin[:8] if pin else 'none'})")
    for (name, entry), (state, message) in zip(entries.items(), results):
        print(f"  {state:<8}{name} ({entry['kind']}, since {entry['added']}): {message}")
    for problem in problems:
        print(f"  {'FIX':<8}{problem}")

    states = {state for state, _ in results}
    if problems or states & {"REMOVE", "REVIEW", "UPDATE", "BROKEN"}:
        return 1
    return 2 if "UNKNOWN" in states else 0


if __name__ == "__main__":
    sys.exit(main())
