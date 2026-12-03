"""Copy the public 0.1 offline catalog into a fresh parallel 0.2 debug app."""
from contextlib import closing
import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import sqlite3
import subprocess
import tempfile

OLD = "de.studipsync.studip_sync_mobile"
NEW = OLD + ".fullsync"
BLOB = re.compile(r"[a-f0-9]{64}\.pdf")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", help="ADB device, for example emulator-5554")
    args = parser.parse_args()
    adb = shutil.which("adb") or str(Path(os.getenv("LOCALAPPDATA", "")) /
                                    "Android/Sdk/platform-tools/adb.exe")
    command = [adb] + (["-s", args.serial] if args.serial else [])

    def run(*parts, **kwargs):
        return subprocess.run(command + list(parts), check=True, **kwargs)

    def shell(script, **kwargs):
        return run("shell", "-T", script, **kwargs)

    def files(package):
        result = shell(f"run-as {package} ls -1 files", capture_output=True)
        return set(result.stdout.decode().splitlines())

    for package in (OLD, NEW):
        shell(f"run-as {package} id", stdout=subprocess.DEVNULL)
        shell(f"am force-stop {package}")
    shell(f"run-as {NEW} mkdir -p files")
    source = files(OLD)
    if "catalog.db" not in source:
        raise SystemExit("Kein Katalog der alten App vorhanden.")
    if any(name.startswith("catalog.db") for name in files(NEW)):
        raise SystemExit("Ziel-App bereits eingerichtet. Vorhandene Daten bleiben erhalten.")

    with tempfile.TemporaryDirectory() as work:
        root = Path(work)

        def copy_from(name, path):
            with path.open("wb") as target:
                run("exec-out", "run-as", OLD, "cat", "files/" + name, stdout=target)

        def install_new(name, path):
            # The final hard link fails atomically if the destination exists.
            with path.open("rb") as data:
                shell(f"run-as {NEW} sh -c 'cat > files/.migration-part'", stdin=data)
            try:
                shell(f"run-as {NEW} ln files/.migration-part files/{name}")
            finally:
                shell(f"run-as {NEW} rm -f files/.migration-part")

        for name in ("catalog.db", "catalog.db-wal", "catalog.db-journal"):
            if name in source:
                copy_from(name, root / name)
        db = sqlite3.connect(root / "catalog.db")
        try:
            if db.execute("PRAGMA user_version").fetchone()[0] != 1:
                raise SystemExit("Migration ist nur für Version 0.1 vorgesehen.")
            if db.execute("PRAGMA quick_check").fetchone() != ("ok",):
                raise SystemExit("Quellkatalog beschädigt.")
            if any(not url.startswith("https://www.iaa.tu-bs.de/vbach/2026-27_WiSe/LA-f-ET/")
                   for (url,) in db.execute("SELECT url FROM docs UNION SELECT url FROM versions")):
                raise SystemExit("Unerwartete Quelle im Katalog.")
            compact = root / "portable.db"
            with closing(sqlite3.connect(compact)) as target:
                db.backup(target)
                target.execute("PRAGMA journal_mode=DELETE")
        finally:
            db.close()
        existing = files(NEW)
        blobs = sorted(name for name in source if BLOB.fullmatch(name))
        for name in blobs:
            if name in existing:
                result = shell(f"run-as {NEW} sha256sum files/{name}", capture_output=True)
                if result.stdout.decode().split()[0] != name[:-4]:
                    raise SystemExit("Abweichende Datei im Ziel. Migration angehalten.")
                continue
            path = root / "blob"
            copy_from(name, path)
            with path.open("rb") as data:
                digest = hashlib.file_digest(data, "sha256").hexdigest()
            if digest != name[:-4]:
                raise SystemExit("Prüfsumme der Quelldatei stimmt nicht.")
            install_new(name, path)
            path.unlink()
        install_new("catalog.db", compact)
    print(f"Katalog und {len(blobs)} öffentliche PDF-Dateien übernommen. Die neue App kann starten.")


if __name__ == "__main__":
    main()
