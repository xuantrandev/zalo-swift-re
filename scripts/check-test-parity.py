#!/usr/bin/env python3
"""Check that upstream test entry points have Monterey XCTest counterparts.

This is a source inventory, not a substitute for executing `swift test`.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# Monterey cannot decode SVG with NSImage; the port tests its WebKit fallback.
RENAMED = {
    ("RuntimeTests.swift", "decodesPercentEncodedSVGAndItRenders"):
        "testDecodesPercentEncodedSVGAndUsesWebKitFallback",
}


def main():
    upstream = ROOT / "Tests/OlazTests"
    port = ROOT / "Tests/MontereyTests"
    errors = []
    covered = 0
    for source in sorted(upstream.glob("*.swift")):
        # Upstream uses parameterless @Test functions and two existing XCTest suites.
        tests = re.findall(r"@Test\b[^\n]*?\bfunc\s+(\w+)\s*\(\s*\)", source.read_text())
        tests += re.findall(r"\bfunc\s+(test\w+)\s*\(\s*\)", source.read_text())
        target = port / source.name
        text = target.read_text() if target.exists() else ""
        if not target.exists():
            errors.append(f"{source.name}: missing XCTest file")
        if re.search(r"\bimport Testing\b|#(?:expect|require)\(", text):
            errors.append(f"{source.name}: still uses Swift Testing")
        available = set(re.findall(r"\bfunc\s+(test\w+)\s*\(\s*\)", text))
        for name in tests:
            expected = RENAMED.get((source.name, name),
                                   name if name.startswith("test") else "test" + name[0].upper() + name[1:])
            if expected not in available:
                errors.append(f"{source.name}: missing {expected}")
            else:
                covered += 1
    if not covered:
        errors.append("No upstream tests found")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    total = sum(len(re.findall(r"\bfunc\s+test\w+\s*\(\s*\)", p.read_text()))
                for p in port.glob("*.swift"))
    print(f"Covered {covered} upstream test entry points in {len(list(upstream.glob('*.swift')))} files; "
          f"{total} Monterey XCTest cases. Execution still required.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
