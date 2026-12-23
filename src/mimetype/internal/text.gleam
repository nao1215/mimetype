//// Splitting, trimming and quoting header text, in linear time and without
//// a list of its characters.
////
//// `string.trim`, `string.split` and `string.split_once` disagree between
//// the targets on a space or a separator that carries a combining mark.
//// Here such a character is neither a space nor a separator. On the
//// JavaScript target `string.pop_grapheme` in a loop and `string.trim` also
//// take time that grows with the square of the length.
////
//// The functions move an offset from one special character to the next
//// one. How `find` gets there is the only part that differs by target.

import gleam/bit_array
import gleam/bool
import gleam/int
import gleam/list
import gleam/result
import gleam/string

// ---------------------------------------------------------------------------
// Splitting and trimming
// ---------------------------------------------------------------------------

/// Splits on every top-level `separator`, keeping separators that sit
/// inside a quoted-string attached to the surrounding text. A backslash
/// inside a quoted-string escapes the next character, so `\"` does not end
/// the string. The parts have no whitespace around them.
pub fn split_unquoted(text: String, on separator: String) -> List(String) {
  split_unquoted_loop(text, separator, 0, 0, [], False)
}

// The open part starts at `start`, and `from` is where to read on.
fn split_unquoted_loop(
  text: String,
  separator: String,
  start: Int,
  from: Int,
  parts: List(String),
  is_quoted: Bool,
) -> List(String) {
  let #(at, end, character) = find(text, from)
  case character, is_quoted {
    "", _ -> list.reverse([copy(trim_range(text, start, at)), ..parts])
    "\"", _ ->
      split_unquoted_loop(text, separator, start, end, parts, !is_quoted)
    "\\", True -> {
      let end = skip_character(text, end)
      split_unquoted_loop(text, separator, start, end, parts, True)
    }
    _, False if character == separator -> {
      let parts = [copy(trim_range(text, start, at)), ..parts]
      split_unquoted_loop(text, separator, end, end, parts, False)
    }
    _, _ -> split_unquoted_loop(text, separator, start, end, parts, is_quoted)
  }
}

// Where to read on after the backslash that ends at `from`.
fn skip_character(text: String, from: Int) -> Int {
  let #(at, end, _) = find(text, from)
  case at == from {
    True -> end
    False -> from
  }
}

/// Splits on every `separator`, also inside quotes. The parts have no
/// whitespace around them.
pub fn split(text: String, on separator: String) -> List(String) {
  split_loop(text, separator, [])
}

fn split_loop(
  text: String,
  separator: String,
  parts: List(String),
) -> List(String) {
  case split_once(text, on: separator) {
    Ok(#(part, rest)) -> split_loop(rest, separator, [part, ..parts])
    Error(Nil) -> list.reverse([trim(text), ..parts])
  }
}

/// Splits at the first `separator`, also inside quotes. The two parts have
/// no whitespace around them. `Error(Nil)` when there is no separator.
pub fn split_once(
  text: String,
  on separator: String,
) -> Result(#(String, String), Nil) {
  split_once_loop(text, separator, 0)
}

fn split_once_loop(
  text: String,
  separator: String,
  from: Int,
) -> Result(#(String, String), Nil) {
  let #(_, end, character) = find(text, from)
  // A few characters, such as U+0600, form one grapheme with the separator
  // after them. It is still a separator.
  case character, string.ends_with(character, separator) {
    "", _ -> Error(Nil)
    _, True -> {
      let before = trim_range(text, 0, end - size_of(separator))
      Ok(#(before, trim_range(text, end, size_of(text))))
    }
    _, False -> split_once_loop(text, separator, end)
  }
}

/// `string.trim`, except that a space with a combining mark stays.
@external(javascript, "./text_ffi.mjs", "trim")
pub fn trim(text: String) -> String {
  trim_range(text, 0, size_of(text))
}

fn trim_range(text: String, start: Int, end: Int) -> String {
  let end = trim_end(text, start, end)
  part(text, trim_start(text, start, end), end)
}

fn trim_end(text: String, start: Int, end: Int) -> Int {
  use <- bool.guard(when: start == end, return: end)
  case space_before(text, end) {
    0 -> end
    size -> trim_end(text, start, end - size)
  }
}

fn trim_start(text: String, start: Int, end: Int) -> Int {
  case part(text, start, end) {
    " " <> _
    | "\t" <> _
    | "\n" <> _
    | "\u{000B}" <> _
    | "\f" <> _
    | "\r" <> _
    | "\u{0085}" <> _
    | "\u{200E}" <> _
    | "\u{200F}" <> _
    | "\u{2028}" <> _
    | "\u{2029}" <> _ -> {
      let #(_, next, character) = find(text, start)
      case is_whitespace(character) {
        True -> trim_start(text, next, end)
        False -> start
      }
    }
    _ -> start
  }
}

fn is_whitespace(character: String) -> Bool {
  case character {
    " "
    | "\t"
    | "\n"
    | "\u{000B}"
    | "\f"
    | "\r"
    | "\u{0085}"
    | "\u{200E}"
    | "\u{200F}"
    | "\u{2028}"
    | "\u{2029}" -> True
    _ -> False
  }
}

// ---------------------------------------------------------------------------
// Quoting
// ---------------------------------------------------------------------------

/// Puts a backslash before every `"` and `\`. A quote with a combining mark
/// does not end a quoted-string, so it is not escaped.
pub fn escape(text: String) -> String {
  escape_loop(text, 0, 0, "")
}

// The text before `start` is in `acc`, and `from` is where to read on.
fn escape_loop(text: String, start: Int, from: Int, acc: String) -> String {
  let #(at, end, character) = find(text, from)
  case character {
    "" -> acc <> part(text, start, at)
    "\"" | "\\" ->
      escape_loop(text, at, end, acc <> part(text, start, at) <> "\\")
    _ -> escape_loop(text, start, end, acc)
  }
}

/// Drops the quotes around a quoted-string and the backslash of every
/// escaped character. Other text stays as it is.
pub fn unquote(text: String) -> String {
  use <- bool.guard(
    when: !{ string.starts_with(text, "\"") && string.ends_with(text, "\"") },
    return: text,
  )
  let #(_, end, _) = find(text, 0)
  // A lone `"` opens and closes nothing.
  use <- bool.guard(when: end == size_of(text), return: text)
  unquote_loop(text, end, end, "")
}

fn unquote_loop(text: String, start: Int, from: Int, acc: String) -> String {
  let #(at, end, character) = find(text, from)
  // The last character is the closing quote.
  case end == size_of(text), character {
    True, _ -> acc <> part(text, start, at)
    False, "\\" -> {
      let next = skip_character(text, end)
      case next == size_of(text) {
        // A backslash before the closing quote has nothing to escape.
        True -> acc <> part(text, start, end)
        False -> unquote_loop(text, end, next, acc <> part(text, start, at))
      }
    }
    False, _ -> unquote_loop(text, start, end, acc)
  }
}

/// Whether `text` is a `token` of RFC 7230 section 3.2.6, one or more
/// printable ASCII characters other than whitespace and
/// `(` `)` `<` `>` `@` `,` `;` `:` `\` `"` `/` `[` `]` `?` `=` `{` `}`.
/// Everything else has to be quoted as a parameter value.
@external(javascript, "./text_ffi.mjs", "is_token")
pub fn is_token(text: String) -> Bool {
  text != "" && has_only_token_bytes(bit_array.from_string(text))
}

fn has_only_token_bytes(bytes: BitArray) -> Bool {
  case bytes {
    <<byte, rest:bytes>> ->
      case is_token_byte(byte) {
        True -> has_only_token_bytes(rest)
        False -> False
      }
    _ -> True
  }
}

fn is_token_byte(byte: Int) -> Bool {
  case byte {
    // ALPHA
    byte if byte >= 65 && byte <= 90 -> True
    byte if byte >= 97 && byte <= 122 -> True
    // DIGIT
    byte if byte >= 48 && byte <= 57 -> True
    // ! # $ % & ' * + - .
    33 | 35 | 36 | 37 | 38 | 39 | 42 | 43 | 45 | 46 -> True
    // ^ _ ` | ~
    94 | 95 | 96 | 124 | 126 -> True
    _ -> False
  }
}

// ---------------------------------------------------------------------------
// Special characters
// ---------------------------------------------------------------------------

/// The next special character at or after `from`, with its start and end.
/// Whitespace, `;`, `,`, `=`, `"` and `\` are special. One with a combining
/// mark on it, or after a character that joins the next one, is returned
/// as the whole grapheme. After the last one the character is `""`, at the
/// end of the text.
@external(javascript, "./text_ffi.mjs", "find")
fn find(text: String, from: Int) -> #(Int, Int, String) {
  case bit_array.from_string(text) {
    <<_:bytes-size(from), rest:bytes>> -> scan(rest, text, from, from)
    _ -> #(from, from, "")
  }
}

// `rest` starts at `at`, and the characters right before it that might join
// the next one start at `high`.
fn scan(
  rest: BitArray,
  text: String,
  at: Int,
  high: Int,
) -> #(Int, Int, String) {
  case rest {
    <<" ":utf8, after:bytes>> -> found(after, text, at, " ", high)
    <<"\t":utf8, after:bytes>> -> found(after, text, at, "\t", high)
    <<"\n":utf8, after:bytes>> -> found(after, text, at, "\n", high)
    <<"\u{000B}":utf8, after:bytes>> -> found(after, text, at, "\u{000B}", high)
    <<"\f":utf8, after:bytes>> -> found(after, text, at, "\f", high)
    <<"\r":utf8, after:bytes>> -> found(after, text, at, "\r", high)
    <<"\"":utf8, after:bytes>> -> found(after, text, at, "\"", high)
    <<",":utf8, after:bytes>> -> found(after, text, at, ",", high)
    <<";":utf8, after:bytes>> -> found(after, text, at, ";", high)
    <<"=":utf8, after:bytes>> -> found(after, text, at, "=", high)
    <<"\\":utf8, after:bytes>> -> found(after, text, at, "\\", high)
    // Any other ASCII character.
    <<0:1, _:7, after:bytes>> -> scan(after, text, at + 1, at + 1)
    <<"\u{0085}":utf8, after:bytes>> -> found(after, text, at, "\u{0085}", high)
    <<"\u{200E}":utf8, after:bytes>> -> found(after, text, at, "\u{200E}", high)
    <<"\u{200F}":utf8, after:bytes>> -> found(after, text, at, "\u{200F}", high)
    <<"\u{2028}":utf8, after:bytes>> -> found(after, text, at, "\u{2028}", high)
    <<"\u{2029}":utf8, after:bytes>> -> found(after, text, at, "\u{2029}", high)
    // U+0080 to U+02FF. No character below the first combining mark,
    // U+0300 (CC 80), joins another one.
    <<0b11000:5, _:11, after:bytes>> | <<0b110010:6, _:10, after:bytes>> ->
      scan(after, text, at + 2, at + 2)
    // Part of a character that might.
    <<_, after:bytes>> -> scan(after, text, at + 1, high)
    _ -> #(at, at, "")
  }
}

fn found(
  after: BitArray,
  text: String,
  at: Int,
  character: String,
  high: Int,
) -> #(Int, Int, String) {
  let end = at + size_of(character)
  let start = case high == at {
    True -> at
    False -> grapheme_start(text, high, end)
  }
  case after {
    // The first combining mark or a later character.
    <<byte, _:bytes>> if byte >= 0xCC -> grapheme_from(text, start)
    _ if start != at -> grapheme_from(text, start)
    _ -> #(at, end, character)
  }
}

// The start of the grapheme that reaches `end`, looking from the grapheme
// that starts at `from`.
fn grapheme_start(text: String, from: Int, end: Int) -> Int {
  let #(_, next, _) = grapheme_from(text, from)
  case next < end {
    True -> grapheme_start(text, next, end)
    False -> from
  }
}

fn grapheme_from(text: String, at: Int) -> #(Int, Int, String) {
  let grapheme =
    part(text, at, size_of(text)) |> string.first |> result.unwrap("")
  #(at, at + size_of(grapheme), grapheme)
}

// The size of the whitespace character that ends at `end`, or 0.
@external(javascript, "./text_ffi.mjs", "space_before")
fn space_before(text: String, end: Int) -> Int {
  case bit_array.from_string(part(text, end - 1, end)) {
    <<" ":utf8>>
    | <<"\t":utf8>>
    | <<"\n":utf8>>
    | <<"\u{000B}":utf8>>
    | <<"\f":utf8>>
    | <<"\r":utf8>> -> 1
    // The last byte of U+0085 and of the three-byte ones.
    <<0x85>> -> size_if_whitespace(text, end, 2)
    <<0x8E>> | <<0x8F>> | <<0xA8>> | <<0xA9>> ->
      size_if_whitespace(text, end, 3)
    _ -> 0
  }
}

fn size_if_whitespace(text: String, end: Int, size: Int) -> Int {
  let start = int.max(end - size, 0)
  case is_whitespace(part(text, start, end)) {
    True -> size
    False -> 0
  }
}

/// The size in the unit of the offsets, UTF-16 code units on JavaScript
/// and bytes on Erlang.
@external(javascript, "./text_ffi.mjs", "size_of")
pub fn size_of(text: String) -> Int {
  bit_array.byte_size(bit_array.from_string(text))
}

// The text from `start` to `end`, without a copy.
@external(javascript, "./text_ffi.mjs", "part")
fn part(text: String, start: Int, end: Int) -> String {
  binary_part(text, start, end - start)
}

@external(erlang, "binary", "part")
@external(javascript, "./text_ffi.mjs", "part")
fn binary_part(text: String, start: Int, size: Int) -> String

// A part of a string keeps all of it in memory on the Erlang target.
@external(erlang, "binary", "copy")
fn copy(text: String) -> String {
  text
}
