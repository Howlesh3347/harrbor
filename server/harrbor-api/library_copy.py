"""Takes the pictures over from Immich into Harrbor's own library.

While Immich is in use, the copy is kept in step: files, dates, albums, stacks,
favourites, trash. Everything keeps its id, so Photos shows the same whichever is
in use, and it can be switched back.

    docker exec harrbor-api python library_copy.py           copies and compares
    docker exec harrbor-api python library_copy.py own       then uses the own one, if nothing differs
    docker exec harrbor-api python library_copy.py immich    back
"""

from __future__ import annotations

import base64
import os
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Any

from fastapi import HTTPException

from own_library import OwnLibrary
from photos import FAVOURITES, TRASH, ImmichLibrary, Library

OWN, IMMICH = "own", "immich"


class InUse:
    """The library that is in use now. The other methods are its."""

    def __init__(self, file: Path, libraries: dict[str, Library]) -> None:
        self._file, self._libraries = file, libraries

    @property
    def name(self) -> str:
        try:
            name = self._file.read_text(encoding="utf-8").strip()
        except OSError:
            name = ""
        return name if name in self._libraries else IMMICH

    def use(self, name: str) -> None:
        new = self._file.with_suffix(".new")
        new.write_text(name, encoding="utf-8")
        os.replace(new, self._file)

    def __getattr__(self, method: str) -> Any:
        return getattr(self._libraries[self.name], method)


class Copy:
    def __init__(self, source: ImmichLibrary, target: OwnLibrary) -> None:
        self.source, self.target = source, target
        self._one = threading.Lock()

    def run(self) -> int:
        """Makes the copy the same. How many files were taken over."""
        with self._one:
            return self._run()

    def _run(self) -> int:
        there = {p["id"]: p for p in self.source.everything()}
        here = {p["id"]: dict(p) for p in self.target.ask("SELECT * FROM pictures")}
        gone = [p for p in here if p not in there]
        if gone and len(gone) > max(20, len(here) // 5) and len(there) < len(here) // 2:
            raise HTTPException(status_code=502, detail="Immich shows far fewer pictures than before. Nothing was changed.")
        self.target.change(("UPDATE pictures SET trashed = 1 WHERE id = ?", [(p,) for p in gone]))
        self.target.delete(gone)
        new = 0
        for picture, about in there.items():
            files = {k: about.pop(k) for k in ("sha1",)}
            if picture not in here:
                self._take(picture, about, files["sha1"])
                new += 1
            elif changed := {k: v for k, v in about.items() if here[picture][k] != v and k != "added"}:
                self.target.change((f"UPDATE pictures SET {', '.join(f'{k} = ?' for k in changed)} WHERE id = ?", (*changed.values(), picture)))
        albums = self.source.albums_whole()
        tags = [(p, t) for p, names in self.source.tags_whole().items() for t in names if p in there]
        self.target.change(
            ("DELETE FROM albums", ()), ("DELETE FROM tags", ()),
            ("INSERT INTO albums VALUES (?, ?, ?)", [(a["id"], a["name"], a["made"]) for a in albums]),
            ("INSERT INTO inside VALUES (?, ?)", [(a["id"], p) for a in albums for p in a["pictures"] if p in there]),
            ("INSERT INTO tags VALUES (?, ?)", tags),
        )
        return new

    def _take(self, picture: str, about: dict[str, Any], sha1: str) -> None:
        fd, temp = tempfile.mkstemp(prefix="taking-over-")
        try:
            with os.fdopen(fd, "wb") as f:
                for part in self.source.original(picture, None)[2]:
                    f.write(part)
            path, check, size = self.target.store(Path(temp), about["name"], about["taken"])
            if check != sha1:
                (self.target.folder / path).unlink(missing_ok=True)
                raise OSError(f"{about['name']} did not arrive as it was")
            try:
                self.target.make_preview(picture, Path(temp), bool(about["video"]), about["seconds"])
            except (OSError, ValueError):
                pass  # made when it is looked at, or a kind that cannot be read
            self.target.keep({**about, "path": path, "sha1": sha1, "bytes": size})
        finally:
            os.unlink(temp)


def compare(a: Library, b: Library) -> list[str]:
    """What Photos would show differently, in words. Nothing: they are the same."""
    found: list[str] = []

    def rows(library: Library, album: str | None) -> list[Any]:
        # Of the same second, the order does not matter.
        return sorted(library.pictures(album), key=lambda r: (-r[2], r[0]))

    def same(what: str, one: Any, other: Any) -> None:
        if one != other:
            found.append(f"{what}: {str(one)[:300]} / {str(other)[:300]}")

    def lists(what: str, album: str | None) -> list[Any]:
        one, other = rows(a, album), rows(b, album)
        same(f"{what}, number", len(one), len(other))
        others = {r[0]: r for r in other}
        for row in one:
            its = others.get(row[0])
            if its and abs(row[1] - its[1]) < 0.002:  # Immich rounds the shape more
                its = [its[0], row[1], *its[2:]]
            same(f"{what} {row[0]}", row, its)
        return one

    shown = lists("Photos", None) + lists("Favourites", FAVOURITES) + lists("Trash", TRASH)
    albums = [{x["id"]: x for x in library.albums()} for library in (a, b)]
    same("Albums", sorted(albums[0]), sorted(albums[1]))
    for album, about in albums[0].items():
        if album in albums[1]:
            same(f"Album {about['name']}", (about["name"], about["count"]), (albums[1][album]["name"], albums[1][album]["count"]))
            lists(f"Album {about['name']}", album)
    every = {r[0] for r in shown}
    texts = [{p: set(t.replace(",", " ").split()) for p, t in library.texts().items()} for library in (a, b)]
    for picture in every:
        same(f"Search {picture}", texts[0].get(picture), texts[1].get(picture))
    todo = list(every)
    while todo:
        picture = todo.pop()
        try:
            one, other = a.picture(picture), b.picture(picture)
        except HTTPException:
            found.append(f"Details {picture}: missing in one of them")
            continue
        for about in (one, other):
            about["albums"], about["tags"] = sorted(about["albums"]), sorted(about["tags"])
            # The first is on top; Immich has no order for the rest.
            about["stack"] = about["stack"][:1] + sorted(about["stack"][1:], key=lambda v: v["id"])
        same(f"Details {one['name']}", one, other)
        new = {v["id"] for v in one["stack"]} - every
        every |= new
        todo += new
    return found


def main() -> int:
    from app import library_copy, library_in_use

    asked = sys.argv[1] if len(sys.argv) > 1 else ""
    if asked == IMMICH:
        library_in_use.use(IMMICH)
        print("Immich is in use.")
        return 0
    if library_in_use.name == OWN:
        print("The own library is in use already.")
        return 0
    start = time.time()
    new = library_copy.run()
    differences = compare(library_copy.source, library_copy.target)
    total, size = library_copy.target.ask("SELECT COUNT(*), COALESCE(SUM(bytes), 0) FROM pictures")[0]
    print(f"{new} files taken over, {total} in all ({size / 1e9:.2f} GB), {time.time() - start:.0f} s")
    print(f"{len(differences)} differences")
    print("\n".join(differences[:30]))
    if asked == OWN and not differences:
        library_in_use.use(OWN)
        print("The own library is in use.")
    return 1 if differences else 0


if __name__ == "__main__":
    sys.exit(main())
