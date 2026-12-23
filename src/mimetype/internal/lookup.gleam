//// Extension and filename lookups on the generated mime-db tables.
////
//// The tables are generated from jshttp/mime-db into `internal/db`.

import gleam/int
import gleam/list
import gleam/order
import gleam/result
import gleam/string
import mimetype/internal/db
import mimetype/internal/text

/// Look up the essence for an extension in any case, with or without
/// leading dots and surrounding whitespace.
pub fn essence_for_extension(extension: String) -> Result(String, Nil) {
  extension |> normalize_extension |> db.extension_to_mime_type
}

/// Return all known extensions for an essence. `Error(Nil)` means the
/// essence is not in the generated database.
///
/// Common community-standard aliases (e.g. `audio/mp3` for the IANA
/// `audio/mpeg`) are canonicalised before the lookup so both spellings
/// yield the same extension set. The DB itself is regenerated from
/// upstream `jshttp/mime-db`, so aliases live here rather than in the
/// FFI tables.
pub fn extensions_for_essence(essence: String) -> Result(List(String), Nil) {
  db.mime_type_to_extensions(canonical_essence(essence))
}

/// Map widely-used but non-IANA media-type spellings onto their
/// IANA-registered canonical form for downstream lookups. `audio/mp3`
/// is the only entry today (the MP3 file format's IANA name is
/// `audio/mpeg`; `audio/mp3` is community-standard but kept here so
/// every caller sees the same extension set). New aliases must be
/// genuinely interchangeable — same payload format, same extension
/// set — not merely related types.
fn canonical_essence(essence: String) -> String {
  case essence {
    "audio/mp3" -> "audio/mpeg"
    _ -> essence
  }
}

/// Trim, drop any leading dots, and lowercase a raw extension string.
///
/// `"  .JPG  "` → `"jpg"`. The result is the empty string when the
/// caller passed something that contained nothing useful (`""`,
/// `"."`, `"...."`, `"   "`, ...), and also for a text that is too long to
/// be a known extension.
fn normalize_extension(extension: String) -> String {
  let extension = extension |> text.trim |> strip_leading_dots
  // The longest extension in the table has 24 characters.
  case int.compare(text.size_of(extension), 256) {
    order.Gt -> ""
    order.Eq | order.Lt -> string.lowercase(extension)
  }
}

fn strip_leading_dots(value: String) -> String {
  case value {
    // A dot before another dot is a grapheme of its own.
    "." <> rest ->
      case string.starts_with(rest, ".") {
        True -> strip_leading_dots(rest)
        // A combining mark belongs to the dot and goes with it.
        False -> strip_leading_dots(string.drop_start(value, 1))
      }
    _ -> value
  }
}

/// Extract the last extension component of a path / filename.
///
/// Returns `Error(Nil)` when the path contains no usable extension —
/// hidden-but-extension-less files (`.gitignore`), bare basenames
/// (`README`), and the empty string. The extension has been through
/// `normalize_extension`.
pub fn extension_from_filename(path: String) -> Result(String, Nil) {
  let name = basename(path)
  case split(name, on: ".") |> list.reverse {
    [] | [_] | ["", ..] | [_, ""] -> Error(Nil)
    [extension, ..] -> Ok(normalize_extension(extension))
  }
}

fn basename(path: String) -> String {
  path
  |> pick(list.first, on: "#")
  |> pick(list.first, on: "?")
  |> pick(list.last, on: "/")
  |> pick(list.last, on: "\\")
}

fn pick(
  value: String,
  part: fn(List(String)) -> Result(String, Nil),
  on separator: String,
) -> String {
  case split(value, on: separator) {
    [_] -> value
    parts -> part(parts) |> result.unwrap(value)
  }
}

/// Splits at every `separator`, also at one that a combining mark follows.
/// `string.split` keeps those together on the Erlang target only.
fn split(value: String, on separator: String) -> List(String) {
  split_with(value, separator, [Global])
}

type SplitOption {
  Global
}

@external(erlang, "binary", "split")
fn split_with(
  value: String,
  separator: String,
  _options: List(SplitOption),
) -> List(String) {
  case string.contains(value, separator) {
    True -> string.split(value, on: separator)
    False -> [value]
  }
}
