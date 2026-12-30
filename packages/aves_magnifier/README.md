# aves_magnifier

The part of [Aves](https://github.com/deckerst/aves) that zooms and moves a
picture, and hands a swipe to the next picture at its edge. By Thibault Deckers,
BSD 3-Clause (LICENSE). Taken from `plugins/aves_magnifier` at commit
d9cf3ea321.

Changed here: without `leak_tracker`, and with the one file it needs from
`aves_utils` (`vector_utils.dart`). Keep it like the original otherwise, so a newer
version can be put in its place.
