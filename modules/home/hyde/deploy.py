"""Deploy HyDE's dotfiles into $HOME from its own deployment manifests.

HyDE describes every file it installs in Scripts/dots/*.toml:

  action = "sync"      HyDE owns the file: overwrite it on every update.
  action = "preserve"  the user owns the file: copy it only when missing.

This script follows the same rules with two differences for NixOS:

  * "sync" entries are only applied when --sync is given (the caller passes
    it when the pinned HyDE revision changes), so a rebuild never undoes a
    change made since the last update.
  * Sources that HyDE downloads at install time are replaced: --link points
    a target at a program from the nix store, --archive maps a download to an
    archive shipped in HyDE's own sources, anything else is skipped because
    the module installs it as a package (fonts, cursors).

Every copied file is a normal file owned by the user and writable, never a
link into the store. A target that already is a link into the store belongs
to home-manager and is left alone.
"""

import argparse
import fnmatch
import os
import shutil
import stat
import sys
import tarfile
import tempfile
import tomllib

STORE = "/nix/store/"


def log(msg):
    print(f"hyde-deploy: {msg}")


def expand(path):
    return os.path.expandvars(path)


def is_store_link(path):
    return os.path.islink(path) and os.path.realpath(path).startswith(STORE)


def ignored(rel, patterns):
    name = os.path.basename(rel)
    return any(
        fnmatch.fnmatch(rel, p) or fnmatch.fnmatch(name, p) or rel.startswith(p.rstrip("/") + "/")
        for p in patterns
    )


def clean_dir(path):
    """Empty a HyDE-owned directory, keeping links that home-manager placed there."""
    if not os.path.isdir(path) or os.path.islink(path):
        return
    for name in os.listdir(path):
        child = os.path.join(path, name)
        if is_store_link(child):
            continue
        if os.path.isdir(child) and not os.path.islink(child):
            clean_dir(child)
            if not os.listdir(child):
                os.rmdir(child)
        else:
            os.unlink(child)


def copy_file(src, dst, overwrite):
    if is_store_link(dst):
        log(f"skip {dst}: managed by home-manager")
        return
    if os.path.lexists(dst) and not overwrite:
        return
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if os.path.lexists(dst):
        if os.path.isdir(dst) and not os.path.islink(dst):
            shutil.rmtree(dst)
        else:
            os.unlink(dst)
    if os.path.islink(src):
        os.symlink(os.readlink(src), dst)
        return
    shutil.copyfile(src, dst)
    mode = stat.S_IMODE(os.stat(src).st_mode) | stat.S_IWUSR | stat.S_IRUSR
    os.chmod(dst, mode)


def copy_tree(src_root, rel, dst_root, overwrite, patterns):
    src = os.path.join(src_root, rel)
    if os.path.isfile(src) or os.path.islink(src):
        if not ignored(rel, patterns):
            copy_file(src, os.path.join(dst_root, rel), overwrite)
        return
    for dirpath, dirnames, filenames in os.walk(src):
        dirnames[:] = [
            d for d in dirnames if not ignored(os.path.relpath(os.path.join(dirpath, d), src_root), patterns)
        ]
        for f in filenames:
            frel = os.path.relpath(os.path.join(dirpath, f), src_root)
            if not ignored(frel, patterns):
                copy_file(os.path.join(dirpath, f), os.path.join(dst_root, frel), overwrite)


def extract(archive, target):
    with tempfile.TemporaryDirectory() as tmp:
        with tarfile.open(archive) as tar:
            tar.extractall(tmp, filter="data")
        top = os.listdir(tmp)
        root = os.path.join(tmp, top[0]) if len(top) == 1 and os.path.isdir(os.path.join(tmp, top[0])) else tmp
        clean_dir(target)
        copy_tree(root, ".", target, True, [])


def entries(manifest):
    """Yield (dot name, defaults, file entry) for every entry in a manifest."""
    with open(manifest, "rb") as fh:
        data = tomllib.load(fh)
    for name, dot in data.items():
        if not isinstance(dot, dict) or name == "global":
            continue
        files = dot.get("files")
        if files is None and "paths" in dot:
            files = [dot]
        for entry in files or []:
            yield name, dot, entry


def deploy(args):
    links = dict(item.split("=", 1) for item in args.link)
    archives = dict(item.split("=", 1) for item in args.archive)
    for manifest in args.manifests:
        for name, dot, entry in entries(manifest):
            action = entry.get("action", dot.get("action", "preserve"))
            if action not in ("sync", "preserve"):
                continue  # "tarball" targets system directories
            overwrite = action == "sync"
            if overwrite and not args.sync:
                continue
            paths = entry.get("paths", ".")
            paths = [paths] if isinstance(paths, str) else paths
            target_root = expand(entry["target_root"])
            source = dot.get("source", "")

            if name in links:
                for p in paths:
                    dst = os.path.join(target_root, p)
                    os.makedirs(os.path.dirname(dst), exist_ok=True)
                    if os.path.lexists(dst) and not os.path.islink(dst):
                        continue
                    if os.path.islink(dst):
                        os.unlink(dst)
                    os.symlink(links[name], dst)
                continue
            if name in archives or source.startswith("Source/"):
                archive = os.path.join(args.source, archives.get(name, source))
                if overwrite or not os.path.exists(target_root):
                    extract(archive, target_root)
                continue
            if "://" in source:
                log(f"skip {name}: installed by the nix module instead")
                continue

            source_root = os.path.join(args.source, entry["source_root"])
            patterns = entry.get("ignored_paths", [])
            for p in paths:
                if not os.path.lexists(os.path.join(source_root, p)):
                    log(f"skip {name}: {p} missing in source")
                    continue
                if overwrite and entry.get("clean_target"):
                    dst = os.path.join(target_root, p)
                    clean_dir(dst)
                copy_tree(source_root, p, target_root, overwrite, patterns)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--source", required=True, help="patched HyDE tree")
    parser.add_argument("--sync", action="store_true", help="also apply sync entries")
    parser.add_argument("--link", action="append", default=[], metavar="DOT=PATH")
    parser.add_argument("--archive", action="append", default=[], metavar="DOT=ARCHIVE")
    parser.add_argument("manifests", nargs="+")
    args = parser.parse_args()

    home = os.environ["HOME"]
    os.environ.setdefault("XDG_CONFIG_HOME", os.path.join(home, ".config"))
    os.environ.setdefault("XDG_DATA_HOME", os.path.join(home, ".local", "share"))
    os.environ.setdefault("XDG_STATE_HOME", os.path.join(home, ".local", "state"))
    os.environ.setdefault("XDG_CACHE_HOME", os.path.join(home, ".cache"))
    deploy(args)
    return 0


if __name__ == "__main__":
    sys.exit(main())
