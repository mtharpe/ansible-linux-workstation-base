#!/usr/bin/env python3
"""Validate all YAML files and static {{ playbook_dir }}/... asset references."""
import pathlib
import re
import sys
import yaml

root = pathlib.Path(".")
errors = 0

for p in sorted(root.rglob("*.yml")):
    try:
        yaml.safe_load(p.read_text(encoding="utf-8"))
    except Exception as exc:
        print(f"YAML ERROR in {p}: {exc}")
        errors += 1

for yml in sorted(root.rglob("roles/*/tasks/*.yml")):
    text = yml.read_text(encoding="utf-8")
    for match in re.finditer(r"\{\{\s*playbook_dir\s*\}\}/([^\s\"'\}]+)", text):
        rel = match.group(1)
        if "{{" in rel:
            continue
        if not (root / rel).exists():
            print(f"MISSING ASSET in {yml}: {rel}")
            errors += 1

print(f"OS vars & asset reference check complete: {errors} errors")
sys.exit(1 if errors else 0)
