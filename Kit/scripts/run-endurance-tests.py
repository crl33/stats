#!/usr/bin/env python3
"""Run the actual Foundation-only endurance ledger and its XCTest cases.

Requires Python 3 and a full Xcode installation selected on macOS.
This does not start Stats, touch SMART or read/write any actual drive counters.
"""
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def extract(source, start, end=None):
    if source.count(start) != 1:
        raise RuntimeError(f"Missing or ambiguous declaration: {start}")
    source = source[source.index(start):]
    if end is not None:
        if source.count(end) != 1:
            raise RuntimeError(f"Missing or ambiguous boundary: {end}")
        source = source[:source.index(end)]
    return source


def xcrun(*args):
    return subprocess.check_output(["xcrun", *args], text=True).strip()


def run():
    source = (ROOT / "Modules/Disk/main.swift").read_text()
    model = extract(source, "internal struct EnduranceDay:", "internal final class EnduranceMonitor")
    source = (ROOT / "Tests/Disk.swift").read_text()
    tests = extract(source, "final class EnduranceTests: XCTestCase")
    names = re.findall(r"^    func (test\w+)\(\)(?: throws)?\s*\{", tests, re.MULTILINE)
    if not names or len(names) != len(set(names)):
        raise RuntimeError("Missing or duplicate endurance tests")

    sdk = xcrun("--sdk", "macosx", "--show-sdk-path")
    platform = Path(xcrun("--sdk", "macosx", "--show-sdk-platform-path"))
    frameworks = platform / "Developer/Library/Frameworks"
    private_frameworks = platform / "Developer/Library/PrivateFrameworks"
    libraries = platform / "Developer/usr/lib"
    if not (frameworks / "XCTest.framework").exists():
        raise RuntimeError("XCTest requires a full Xcode installation")

    with tempfile.TemporaryDirectory(prefix="stats-endurance-tests-") as directory:
        build = Path(directory)
        (build / "Ledger.swift").write_text("import Foundation\n" + model)
        (build / "Tests.swift").write_text("import XCTest\nimport Foundation\n" + tests)
        (build / "main.swift").write_text(
            "import XCTest\nimport Darwin\n"
            "let suite = EnduranceTests.defaultTestSuite\n"
            "suite.run()\n"
            f"exit(suite.testRun?.hasSucceeded == true && suite.testRun?.executionCount == {len(names)} ? 0 : 1)\n"
        )
        executable = build / "endurance-tests"
        command = ["xcrun", "swiftc", "-sdk", sdk, "-swift-version", "5",
                   "-module-cache-path", str(build / "cache"),
                   "-I", str(libraries), "-L", str(libraries),
                   "-Xlinker", "-rpath", "-Xlinker", str(libraries),
                   "-F", str(frameworks), "-Xlinker", "-rpath", "-Xlinker", str(frameworks),
                   "-Xlinker", "-rpath", "-Xlinker", str(private_frameworks),
                   str(build / "Ledger.swift"), str(build / "Tests.swift"), str(build / "main.swift"),
                   "-o", str(executable)]
        env = dict(os.environ, SWIFT_MODULECACHE_PATH=str(build / "cache"))
        print(f"Running {len(names)} actual endurance ledger tests", flush=True)
        subprocess.run(command, check=True, env=env, timeout=180)
        subprocess.run([str(executable)], check=True, env=env, timeout=60)


if __name__ == "__main__":
    run()
