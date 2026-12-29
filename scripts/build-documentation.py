#!/usr/bin/env python3
"""Build and verify DocC with the Swift toolchain, without package plugins."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
from urllib.parse import unquote, urlsplit


REPO = Path(__file__).resolve().parents[1]
CATALOG = REPO / "Sources/SpecificationTrace/Documentation.docc"
MODULE = "SpecificationTrace"


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def run(command, env, capture=False):
    print("+ " + " ".join(map(str, command)), flush=True)
    return subprocess.run(
        list(map(str, command)), cwd=REPO, env=env, check=True,
        text=True, stdout=subprocess.PIPE if capture else None,
    ).stdout


def verify_site(site):
    """Check rendered routes, local references, and static resource paths."""
    root = site / "data/documentation/specificationtrace.json"
    require(root.is_file(), f"Missing module JSON: {root}")
    require((site / ".nojekyll").is_file(), "Missing .nojekyll")
    require("./documentation/specificationtrace/" in (site / "index.html").read_text(), "Missing root redirect")
    for article in CATALOG.glob("*.md"):
        if article.stem != MODULE:
            page = site / "data/documentation/specificationtrace" / (article.stem.lower() + ".json")
            require(page.is_file(), f"Missing article JSON: {page}")
    pages = list((site / "data/documentation").rglob("*.json"))
    references = 0
    for page in pages:
        data = json.loads(page.read_text())
        route = unquote(urlsplit(data["identifier"]["url"]).path).lower()
        html = site / route.lstrip("/") / "index.html"
        require(html.is_file(), f"Missing static route: {html}")
        html_text = html.read_text()
        require('var baseUrl = "/SpecificationTrace/"' in html_text, f"Wrong base path: {html}")
        for asset in re.findall(r'(?:src|href)="(/SpecificationTrace/[^"?#]+)', html_text):
            require((site / unquote(asset.removeprefix("/SpecificationTrace/"))).is_file(), f"Missing asset: {asset}")
        for reference in data.get("references", {}).values():
            url = reference.get("url", "")
            path = unquote(urlsplit(url).path)
            if reference.get("type") == "topic" and path.startswith("/documentation/"):
                target = site / "data" / (path.lstrip("/") + ".json")
                require(target.is_file(), f"Broken local reference in {page}: {url}")
                references += 1
    print(f"Verified {len(pages)} rendered pages and {references} local topic references.")


def verify_examples(build_root, cache, env):
    """Compile and execute the exact Swift fences as external public consumers."""
    fixture = build_root / "examples"
    fixture.mkdir(exist_ok=True)
    targets = []
    files = [REPO / "README.md", *sorted(CATALOG.glob("*.md"))]
    for source in files:
        for index, code in enumerate(re.findall(r"```swift\n(.*?)\n```", source.read_text(), re.S)):
            name = f"Example{len(targets)}"
            target = fixture / "Sources" / name
            target.mkdir(parents=True, exist_ok=True)
            # SwiftPM treats main.swift as top-level code; @main needs another filename.
            filename = "Example.swift" if "@main" in code else "main.swift"
            (target / filename).write_text(code + "\n")
            targets.append(name)
            print(f"Example {name}: {source.relative_to(REPO)} Swift block {index + 1}")
    require(targets, "No Swift examples found")
    declarations = ",\n".join(
        f'.executableTarget(name: "{name}", dependencies: '
        '[.product(name: "SpecificationTrace", package: "SpecificationTrace")])'
        for name in targets
    )
    # JSON string escaping is valid for these absolute Swift string literals.
    manifest = (
        '// swift-tools-version: 6.1\nimport PackageDescription\n'
        'let package = Package(name: "DocumentationExamples", '
        'platforms: [.macOS(.v10_15)], dependencies: ['
        f'.package(name: "SpecificationTrace", path: {json.dumps(str(REPO), ensure_ascii=False)})], '
        f'targets: [{declarations}])\n'
    )
    (fixture / "Package.swift").write_text(manifest)
    options = ["--package-path", fixture, "--scratch-path", build_root / "examples-build",
               "--cache-path", cache, "-Xswiftc", "-module-cache-path",
               "-Xswiftc", env["SWIFTPM_MODULECACHE_OVERRIDE"],
               "-Xswiftc", "-warnings-as-errors"]
    run(["swift", "build", *options, "-j", "4"], env)
    for name in targets:
        run(["swift", "run", *options, "--skip-build", name], env)
    print(f"Compiled and executed {len(targets)} public-module examples.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build-root", type=Path, required=True,
                        help="New or empty output directory outside the checkout")
    parser.add_argument("--cache-path", type=Path, required=True,
                        help="SwiftPM shared cache directory")
    args = parser.parse_args()
    if args.build_root.is_symlink() or args.cache_path.is_symlink():
        parser.error("Output and cache paths must not be symlinks")
    build_root = args.build_root.resolve()
    cache = args.cache_path.resolve()
    if build_root == Path(build_root.anchor) or cache == Path(cache.anchor):
        parser.error("Output and cache paths must not be filesystem roots")
    if build_root == REPO or REPO in build_root.parents or build_root in REPO.parents:
        parser.error("--build-root must be separate from the source checkout")
    if cache == build_root or build_root in cache.parents or cache in build_root.parents:
        parser.error("Output and cache paths must be separate directories")
    if build_root.exists() and (not build_root.is_dir() or any(build_root.iterdir())):
        parser.error("--build-root must be new or empty; existing files are never removed")
    build_root.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    for key, directory in {
        "TMPDIR": build_root / "tmp",
        "CLANG_MODULE_CACHE_PATH": build_root / "clang-module-cache",
        "SWIFTPM_MODULECACHE_OVERRIDE": build_root / "module-cache",
    }.items():
        directory.mkdir(exist_ok=True)
        env[key] = str(directory)
    cache.mkdir(parents=True, exist_ok=True)
    scratch = build_root / "swiftpm"
    run(["swift", "--version"], env)
    build_options = ["--scratch-path", scratch, "--cache-path", cache,
                     "-Xswiftc", "-module-cache-path",
                     "-Xswiftc", env["SWIFTPM_MODULECACHE_OVERRIDE"],
                     "-Xswiftc", "-warnings-as-errors", "--target", MODULE]
    run(["swift", "build", *build_options], env)
    binary_path = Path(run(["swift", "build", *build_options, "--show-bin-path"],
                           env, capture=True).strip()).resolve()
    require(scratch.resolve() in binary_path.parents, f"Products outside scratch directory: {binary_path}")
    # SwiftPM's native and Swift Build engines use different module locations.
    imports = [binary_path / "Modules", binary_path]
    require(any((path / f"{MODULE}.swiftmodule").exists() for path in imports),
            f"Missing built public module under {binary_path}")
    target = json.loads(run(["swiftc", "-print-target-info"], env, capture=True))["target"]["triple"]
    sdk = run(["xcrun", "--sdk", "macosx", "--show-sdk-path"], env, capture=True).strip()
    graph_directory = build_root / "symbolgraph"
    graph_directory.mkdir()
    run(["swift", "symbolgraph-extract", "-module-name", MODULE,
         "-target", target, "-sdk", sdk,
         "-I", imports[0], "-I", imports[1],
         "-module-cache-path", env["SWIFTPM_MODULECACHE_OVERRIDE"],
         "-minimum-access-level", "public", "-output-dir", graph_directory], env)
    require((graph_directory / f"{MODULE}.symbols.json").is_file(), f"Missing graph: {graph_directory}")
    for graph_file in graph_directory.glob("*.symbols.json"):
        graph = json.loads(graph_file.read_text())
        require(graph["module"]["name"] == MODULE, f"Unexpected graph module: {graph_file}")
        require(graph["symbols"] and all(symbol["accessLevel"] in {"public", "open"}
                                        for symbol in graph["symbols"]),
                f"Expected a nonempty public symbol graph: {graph_file}")
    site = build_root / "site"
    docc = run(["xcrun", "--find", "docc"], env, capture=True).strip()
    run([docc, "convert", CATALOG, "--additional-symbol-graph-dir", graph_directory,
         "--output-path", site, "--warnings-as-errors",
         "--fallback-display-name", MODULE,
         "--fallback-bundle-identifier", "org.soundblaster.SpecificationTrace",
         "--fallback-default-module-kind", "Library",
         "--transform-for-static-hosting", "--hosting-base-path", MODULE], env)
    (site / ".nojekyll").touch()
    (site / "index.html").write_text(
        '<!doctype html>\n<html lang="en"><head><meta charset="utf-8">'
        '<title>SpecificationTrace Documentation</title>'
        '<meta http-equiv="refresh" content="0; url=./documentation/specificationtrace/">'
        '<link rel="canonical" href="./documentation/specificationtrace/">'
        '</head><body><p><a href="./documentation/specificationtrace/">'
        'Open SpecificationTrace Documentation</a></p></body></html>\n'
    )
    verify_site(site)
    verify_examples(build_root, cache, env)
    print(f"Ready for static hosting at /SpecificationTrace/: {site}")


if __name__ == "__main__":
    main()
