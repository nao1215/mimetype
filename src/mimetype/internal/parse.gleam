//// RFC 7230 §3.2.6 / RFC 6838 parsing and serialisation primitives.
////
//// All functions in this module operate on plain strings and
//// `(name, value)` tuples — none of them know about the public
//// `MimeType` opaque value. The facade (`mimetype`) wraps the
//// `(essence, parameters)` pair returned here into a `MimeType`.
////
//// Exposes:
////   - `parse_string` — wire-format parser, returns the essence and
////     the parsed parameter list.
////   - `serialise` — the symmetric inverse of `parse_string`. Quotes
////     parameter values that aren't a valid RFC 7230 token.
////   - `is_token` — RFC 7230 §3.2.6 token predicate, also used for the
////     type of a `type/*` range in `mimetype/accept`.

import gleam/bool
import gleam/list
import gleam/result
import gleam/string

/// Parse-side failure modes. Internal — the facade translates these
/// into its public `ParseError` constructors before returning to the
/// caller.
pub type ParseFailure {
  /// Input was empty or whitespace-only.
  Empty
  /// Input did not match the `type/subtype` essence shape; carries
  /// the original string for the caller's `InvalidMimeType` payload.
  InvalidEssence(original: String)
  /// A parameter name was not a valid RFC 7230 §3.2.6 token — most
  /// often because it contained whitespace (SP, HTAB) or another
  /// non-tchar codepoint. Carries the offending name (trimmed but
  /// not case-folded) so the facade can render an actionable error.
  InvalidParameterName(name: String)
  /// A parameter value contained an ASCII control byte that is valid
  /// in neither `token` nor `quoted-string` per RFC 7231 §3.1.1.1.
  /// `byte` is the offending codepoint (0..31 except 9; or 127);
  /// `parameter` is the parameter name whose value was rejected so
  /// the caller can render an actionable error.
  InvalidParameterValue(parameter: String, byte: Int)
  /// A `;`-separated segment was not a well-formed `name=value`
  /// parameter — a trailing / bare / consecutive `;` (empty segment),
  /// a segment with no `=value`, or an empty parameter name (`;=v`).
  /// Only the strict parse path emits this; the lenient path drops
  /// such segments. Carries the offending segment (trimmed).
  MalformedParameter(segment: String)
}

/// Parse a wire-format MIME string into its essence + parameter list.
///
/// Rejects parameter values containing ASCII control bytes (0x00-0x1F
/// except HTAB `0x09`, plus DEL `0x7F`): these are valid in neither
/// `token` nor `quoted-string` per RFC 7231 §3.1.1.1, and emitting
/// them on the wire produces a `Content-Type` header that downstream
/// HTTP libraries refuse. Returns `InvalidParameterValue(parameter,
/// byte)` naming the offending parameter and the rejected codepoint.
pub fn parse_string(
  input: String,
) -> Result(#(String, List(#(String, String))), ParseFailure) {
  parse_string_with(input, strict: False)
}

/// Strict variant of [`parse_string`](#parse_string): each `;`-separated
/// segment MUST be a well-formed `name=value` parameter per RFC 7231
/// §3.1.1.1. A trailing / bare / consecutive `;`, a segment with no
/// `=value`, and an empty parameter name are rejected with
/// `MalformedParameter(segment)` instead of being silently dropped.
pub fn parse_string_strict(
  input: String,
) -> Result(#(String, List(#(String, String))), ParseFailure) {
  parse_string_with(input, strict: True)
}

fn parse_string_with(
  input: String,
  strict strict: Bool,
) -> Result(#(String, List(#(String, String))), ParseFailure) {
  use <- bool.guard(when: string.trim_start(input) == "", return: Error(Empty))
  case input |> string.to_graphemes |> split_unquoted(on: ";") {
    [] -> Error(Empty)
    [head, ..rest] -> {
      let essence_value = head |> string.concat |> string.lowercase
      use <- bool.guard(
        when: !valid_essence(essence_value),
        return: Error(InvalidEssence(input)),
      )
      parse_parameters(rest, strict)
      |> result.map(fn(parameters) { #(essence_value, parameters) })
    }
  }
}

/// Serialise an `(essence, parameters)` pair back to wire format.
///
/// Whitespace is normalised (`type/subtype; key=value`, single space
/// after each `;`). Parameter values that are not a valid `token` per
/// RFC 7230 §3.2.6 — including the empty string and any value
/// containing whitespace, `;`, `,`, `"`, etc. — are wrapped in a
/// quoted-string with inner `"` and `\` backslash-escaped.
pub fn serialise(
  essence: String,
  parameters: List(#(String, String)),
) -> String {
  case parameters {
    [] -> essence
    _ -> {
      let serialised_parameters =
        parameters
        |> list.map(fn(parameter) {
          parameter.0 <> "=" <> quote_value(parameter.1)
        })
        |> string.join("; ")
      essence <> "; " <> serialised_parameters
    }
  }
}

/// Check whether `s` is a non-empty `token` per RFC 7230 §3.2.6:
/// `1*tchar`, where `tchar` is a printable ASCII character that is
/// neither whitespace, a control character, nor an HTTP separator
/// (`(` `)` `<` `>` `@` `,` `;` `:` `\` `"` `/` `[` `]` `?` `=` `{` `}`).
pub fn is_token(value: String) -> Bool {
  value != "" && has_only_token_characters(string.to_utf_codepoints(value))
}

// ---------------------------------------------------------------------------
// Internal helpers
// ---------------------------------------------------------------------------

// The text of a header is cut into graphemes once and handled as a list
// from there on. `string.pop_grapheme` in a loop reads the whole rest of
// the text again for every grapheme on the JavaScript target, and
// `string.trim`, `string.split` and `string.split_once` disagree between
// the targets on a space or a separator that carries a combining mark.
// Here such a character is neither a space nor a separator.

/// Split on every top-level `separator` (a single grapheme), keeping
/// separators that sit inside a quoted-string attached to the
/// surrounding value. A backslash inside a quoted-string escapes the
/// next grapheme, so `\"` does not end the string. The parts have no
/// whitespace around them.
pub fn split_unquoted(
  graphemes: List(String),
  on separator: String,
) -> List(List(String)) {
  split_unquoted_loop(graphemes, separator, [], [], Outside)
}

/// Where the scan is relative to a quoted-string.
type Quoting {
  Outside
  Inside
  /// Right after a backslash inside a quoted-string.
  Escaped
}

// `part` holds the graphemes of the open part, last one first.
fn split_unquoted_loop(
  remaining: List(String),
  separator: String,
  part: List(String),
  parts: List(List(String)),
  quoting: Quoting,
) -> List(List(String)) {
  case remaining {
    [] -> list.reverse([trim_reversed(part), ..parts])
    [grapheme, ..rest] ->
      case quoting, grapheme {
        Outside, _ if grapheme == separator -> {
          let parts = [trim_reversed(part), ..parts]
          split_unquoted_loop(rest, separator, [], parts, Outside)
        }
        Outside, "\"" | Escaped, _ ->
          split_unquoted_loop(
            rest,
            separator,
            [grapheme, ..part],
            parts,
            Inside,
          )
        Inside, "\\" ->
          split_unquoted_loop(
            rest,
            separator,
            [grapheme, ..part],
            parts,
            Escaped,
          )
        Inside, "\"" ->
          split_unquoted_loop(
            rest,
            separator,
            [grapheme, ..part],
            parts,
            Outside,
          )
        Outside, _ | Inside, _ ->
          split_unquoted_loop(
            rest,
            separator,
            [grapheme, ..part],
            parts,
            quoting,
          )
      }
  }
}

/// Split at the first `separator`, also inside quotes. The two parts have
/// no whitespace around them. `Error(Nil)` when there is no separator.
pub fn split_once(
  graphemes: List(String),
  on separator: String,
) -> Result(#(List(String), List(String)), Nil) {
  split_once_loop(graphemes, separator, [])
}

/// Split at every `separator`, also inside quotes. `graphemes` has no
/// whitespace around it, and neither have the parts.
pub fn split(
  graphemes: List(String),
  on separator: String,
) -> List(List(String)) {
  split_loop(graphemes, separator, [])
}

fn split_loop(
  remaining: List(String),
  separator: String,
  parts: List(List(String)),
) -> List(List(String)) {
  case split_once(remaining, on: separator) {
    Ok(#(part, rest)) -> split_loop(rest, separator, [part, ..parts])
    Error(Nil) -> list.reverse([remaining, ..parts])
  }
}

fn split_once_loop(
  remaining: List(String),
  separator: String,
  before: List(String),
) -> Result(#(List(String), List(String)), Nil) {
  case remaining {
    [] -> Error(Nil)
    [grapheme, ..rest] ->
      case string.ends_with(grapheme, separator) {
        True -> {
          let before = case without_last(grapheme, separator) {
            "" -> before
            prefix -> [prefix, ..before]
          }
          Ok(#(trim_reversed(before), trim_start(rest)))
        }
        False -> split_once_loop(rest, separator, [grapheme, ..before])
      }
  }
}

// A few characters, such as U+0600, form one grapheme with the character
// after them. That one is still a space or a separator.
fn without_last(grapheme: String, character: String) -> String {
  use <- bool.guard(
    when: !string.ends_with(grapheme, character),
    return: grapheme,
  )
  grapheme |> string.split(on: character) |> string.concat
}

// Puts reversed graphemes in order, without the whitespace around them.
fn trim_reversed(graphemes: List(String)) -> List(String) {
  case trim_start(graphemes) {
    [] -> []
    [last, ..before] ->
      [without_last(last, " "), ..before] |> list.reverse |> trim_start
  }
}

fn trim_start(graphemes: List(String)) -> List(String) {
  case graphemes {
    [grapheme, ..rest] ->
      case is_whitespace(grapheme) {
        True -> trim_start(rest)
        False -> graphemes
      }
    [] -> []
  }
}

// The characters that `string.trim` removes (Unicode Pattern_White_Space).
fn is_whitespace(grapheme: String) -> Bool {
  case grapheme {
    " "
    | "\t"
    | "\n"
    | "\r"
    | "\r\n"
    | "\u{000B}"
    | "\f"
    | "\u{0085}"
    | "\u{200E}"
    | "\u{200F}"
    | "\u{2028}"
    | "\u{2029}" -> True
    _ -> False
  }
}

fn valid_essence(essence: String) -> Bool {
  case string.split_once(essence, on: "/") {
    Ok(#(type_, subtype)) -> is_token(type_) && is_token(subtype)
    Error(Nil) -> False
  }
}

fn has_only_token_characters(codepoints: List(UtfCodepoint)) -> Bool {
  list.all(codepoints, fn(codepoint) {
    is_token_character(string.utf_codepoint_to_int(codepoint))
  })
}

fn is_token_character(codepoint: Int) -> Bool {
  case codepoint {
    // ALPHA
    codepoint if codepoint >= 65 && codepoint <= 90 -> True
    codepoint if codepoint >= 97 && codepoint <= 122 -> True
    // DIGIT
    codepoint if codepoint >= 48 && codepoint <= 57 -> True
    // ! # $ % & ' * + - .
    33 | 35 | 36 | 37 | 38 | 39 | 42 | 43 | 45 | 46 -> True
    // ^ _ ` | ~
    94 | 95 | 96 | 124 | 126 -> True
    _ -> False
  }
}

fn parse_parameters(
  segments: List(List(String)),
  strict: Bool,
) -> Result(List(#(String, String)), ParseFailure) {
  segments
  |> list.try_fold([], fn(acc, segment) {
    parse_parameter_segment(acc, segment, strict)
  })
  |> result.map(list.reverse)
}

// Lenient (`strict: False`): non-`name=value` and empty-name segments are
// dropped so a stray `;` mid-string does not abort the parse — the
// behaviour real-world HTTP `Content-Type` headers rely on. Strict
// (`strict: True`, via `parse_string_strict`): the same segments are
// rejected with `MalformedParameter` per RFC 7231 §3.1.1.1. Forbidden
// control bytes inside a value abort in both modes, naming the parameter.
fn parse_parameter_segment(
  acc: List(#(String, String)),
  segment: List(String),
  strict: Bool,
) -> Result(List(#(String, String)), ParseFailure) {
  case split_once(segment, on: "=") {
    Error(Nil) ->
      case strict {
        True -> Error(MalformedParameter(segment: string.concat(segment)))
        False -> Ok(acc)
      }
    Ok(#(name, value)) -> {
      let name = string.concat(name)
      let normalized_name = string.lowercase(name)
      let normalized_value = unquote_value(value)
      use <- bool.guard(when: normalized_name == "", return: case strict {
        True -> Error(MalformedParameter(segment: string.concat(segment)))
        False -> Ok(acc)
      })
      // RFC 9110 §5.6.6 / RFC 7230 §3.2.6: parameter-name = token.
      // Reject whitespace and other non-tchar codepoints in names so
      // round-tripping through `serialise` cannot emit a malformed
      // Content-Type header. The lenient acceptance of trailing `;`,
      // `;;`, `key` (no `=`), and empty unquoted values is kept here
      // because those segments are dropped before reaching this
      // guard.
      use <- bool.guard(
        when: !is_token(normalized_name),
        return: Error(InvalidParameterName(name:)),
      )
      case forbidden_control_byte(<<normalized_value:utf8>>) {
        Ok(byte) ->
          Error(InvalidParameterValue(parameter: normalized_name, byte: byte))
        Error(Nil) -> Ok([#(normalized_name, normalized_value), ..acc])
      }
    }
  }
}

/// The first ASCII control byte in `value` that is invalid in a parameter
/// value, or `Error(Nil)` if every byte is allowed.
/// Allowed: HTAB (0x09) and every byte at or above 0x20 except DEL
/// (0x7F). Rejected: 0x00-0x08, 0x0A-0x1F, 0x7F.
fn forbidden_control_byte(value: BitArray) -> Result(Int, Nil) {
  case value {
    <<byte, _:bits>> if byte < 32 && byte != 9 || byte == 127 -> Ok(byte)
    <<_, rest:bits>> -> forbidden_control_byte(rest)
    _ -> Error(Nil)
  }
}

/// Wrap a parameter value for serialisation per RFC 7230 §3.2.6.
fn quote_value(value: String) -> String {
  let codepoints = string.to_utf_codepoints(value)
  use <- bool.guard(
    when: value != "" && has_only_token_characters(codepoints),
    return: value,
  )
  "\"" <> escape_quoted(value, codepoints) <> "\""
}

fn escape_quoted(value: String, codepoints: List(UtfCodepoint)) -> String {
  // The first combining mark is U+0300. Below it every character is a
  // grapheme, and cutting the text into them only takes time.
  let has_no_marks =
    list.all(codepoints, fn(codepoint) {
      string.utf_codepoint_to_int(codepoint) < 0x300
    })
  case string.utf_codepoint(0x5C) {
    Ok(backslash) if has_no_marks -> escape_codepoints(codepoints, backslash, [])
    // A quote with a combining mark does not end a quoted-string, so it
    // is not escaped.
    _ -> value |> string.to_graphemes |> escape_graphemes("")
  }
}

fn escape_codepoints(
  remaining: List(UtfCodepoint),
  backslash: UtfCodepoint,
  acc: List(UtfCodepoint),
) -> String {
  case remaining {
    [] -> acc |> list.reverse |> string.from_utf_codepoints
    [codepoint, ..rest] ->
      case string.utf_codepoint_to_int(codepoint) {
        0x22 | 0x5C ->
          escape_codepoints(rest, backslash, [codepoint, backslash, ..acc])
        _ -> escape_codepoints(rest, backslash, [codepoint, ..acc])
      }
  }
}

fn escape_graphemes(remaining: List(String), acc: String) -> String {
  case remaining {
    [] -> acc
    ["\"", ..rest] -> escape_graphemes(rest, acc <> "\\\"")
    ["\\", ..rest] -> escape_graphemes(rest, acc <> "\\\\")
    [other, ..rest] -> escape_graphemes(rest, acc <> other)
  }
}

/// Unwrap a parameter value from RFC 7230 §3.2.6 quoted-string form.
fn unquote_value(graphemes: List(String)) -> String {
  let value = string.concat(graphemes)
  case graphemes {
    // A lone `"` opens and closes nothing.
    [_, _, ..] ->
      case string.starts_with(value, "\"") && string.ends_with(value, "\"") {
        True -> graphemes |> list.drop(1) |> unescape_quoted("")
        False -> value
      }
    [] | [_] -> value
  }
}

// The last grapheme is the closing quote.
fn unescape_quoted(remaining: List(String), acc: String) -> String {
  case remaining {
    [] | [_] -> acc
    // Trailing lone backslash: keep it as-is.
    ["\\", _] -> acc <> "\\"
    ["\\", escaped, ..rest] -> unescape_quoted(rest, acc <> escaped)
    [other, ..rest] -> unescape_quoted(rest, acc <> other)
  }
}
