"""Check the actual macOS runtime classpath, then print the roots for jlink."""
from collections import Counter
from urllib.parse import unquote
from pathlib import Path
import re
import subprocess
import sys
import zipfile


def modules(directory: Path, report: Path) -> str:
    # Pass a classpath (as used by jpackage), not a JPMS module path. Include classes
    # not directly invoked by main, such as SDK adapters discovered by ServiceLoader.
    jars = sorted(directory.glob("*.jar"))
    with zipfile.ZipFile(directory / "agent.jar") as archive:
        manifest = archive.read("META-INF/MANIFEST.MF").decode().replace("\r\n ", "")
    paths = next(line for line in manifest.splitlines() if line.startswith("Class-Path: "))
    expected = {unquote(name) for name in paths.split()[1:]} | {"agent.jar"}
    actual = {jar.name for jar in jars}
    if actual != expected:
        raise RuntimeError(f"Local classpath mismatch, missing {sorted(expected - actual)}, "
                           f"unexpected {sorted(actual - expected)}")
    packages = set()
    for jar in jars:
        with zipfile.ZipFile(jar) as archive:
            # Apple inspects native code inside JARs, which the outer codesign step cannot sign.
            embedded = [name for name in archive.namelist() if name.lower().endswith((".dylib", ".jnilib"))]
            if embedded:
                raise RuntimeError(f"Embedded macOS libraries in {jar.name}: {embedded}. "
                                   "Exclude unused dependencies or ship separately signed libraries.")
            packages.update(name.rpartition("/")[0].replace("/", ".")
                            for name in archive.namelist() if name.endswith(".class"))

    # The Mac host has no provider credentials or direct inference fallback.
    # Check the actual class files, including any transitively bundled dependencies.
    forbidden = ("com.openai", "com.google.genai", "io.agentscope.extensions.model",
                 "com.donts.backend.agent.infrastructure.engine.model.provider")
    providers = sorted(p for p in packages if any(p == q or p.startswith(q + ".") for q in forbidden))
    if providers:
        raise RuntimeError(f"Server-only model code in local bundle: {providers[:3]}")

    def jdeps(*flags):
        command = ["jdeps", "-J-Duser.language=en", "-J-Duser.country=US", "--multi-release", "25",
                   "--class-path", "*", "-include", ".*", "--recursive", *flags, "agent.jar"]
        return subprocess.run(command, cwd=directory, check=True, text=True, stdout=subprocess.PIPE).stdout

    # Some dependencies refer to optional modules for other hosts, e.g. Android,
    # PostgreSQL and servlet servers. Keep the full diagnostics, including removed
    # internal JDK APIs. A missing class in a shipped API signals version skew.
    missing = jdeps("--missing-deps")
    report.write_text(missing, encoding="utf-8")
    external = Counter()
    for line in missing.splitlines():
        if not line.strip() or ".jar -> " in line:
            continue
        origin, arrow, target, reason = line.split(maxsplit=3)
        if arrow != "->" or reason not in ("not found", "JDK removed internal API"):
            raise RuntimeError("Unexpected jdeps diagnostic: " + line)
        package = target.rpartition(".")[0]
        if (origin.startswith("com.donts.") or target.startswith(("java.", "jdk.", "com.donts."))
                or (package in packages and package != "org.jetbrains.annotations")):
            raise RuntimeError(f"Unresolved runtime dependency: {line.strip()} (see {report})")
        external[".".join(package.split(".")[:2])] += 1
    if external:
        print(f"Warning: third-party references not on the local classpath. Inspect {report}",
              file=sys.stderr)
        print(", ".join(f"{name} ({count})" for name, count in sorted(external.items())), file=sys.stderr)

    roots = jdeps("--print-module-deps", *(["--ignore-missing-deps"] if external else [])).strip()
    if not re.fullmatch(r"(?:java|jdk)\.[\w.]+(?:,(?:java|jdk)\.[\w.]+)*", roots):
        raise RuntimeError("Invalid jdeps module list: " + roots)
    return roots


if __name__ == "__main__":
    print(modules(Path(sys.argv[1]), Path(sys.argv[2])))
