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
  let trimmed = string.trim(input)
  use <- bool.guard(when: trimmed == "", return: Error(Empty))
  case split_unquoted(trimmed, on: ";") {
    [] -> Error(Empty)
    [head, ..rest] -> {
      let essence_value = head |> string.trim |> string.lowercase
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
  use <- bool.guard(when: value == "", return: False)
  string.to_utf_codepoints(value)
  |> list.all(fn(codepoint) {
    is_token_character(string.utf_codepoint_to_int(codepoint))
  })
}

// ---------------------------------------------------------------------------
// Internal helpers
// ---------------------------------------------------------------------------

/// Split on every top-level `separator` (a single grapheme), keeping
/// separators that sit inside a quoted-string attached to the
/// surrounding value. A backslash inside a quoted-string escapes the
/// next grapheme, so `\"` does not end the string.
pub fn split_unquoted(value: String, on separator: String) -> List(String) {
  split_unquoted_loop(value, separator, "", [], False, False)
  |> list.reverse
}

fn split_unquoted_loop(
  remaining: String,
  separator: String,
  current: String,
  acc: List(String),
  in_quote: Bool,
  escape: Bool,
) -> List(String) {
  case string.pop_grapheme(remaining) {
    Error(Nil) -> [current, ..acc]
    Ok(#(grapheme, rest)) -> {
      let #(current, acc, in_quote, escape) = case escape, grapheme, in_quote {
        True, _, _ -> #(current <> grapheme, acc, in_quote, False)
        False, "\\", True -> #(current <> grapheme, acc, in_quote, True)
        False, "\"", _ -> #(current <> grapheme, acc, !in_quote, False)
        False, _, False if grapheme == separator -> #(
          "",
          [current, ..acc],
          False,
          False,
        )
        False, _, _ -> #(current <> grapheme, acc, in_quote, False)
      }
      split_unquoted_loop(rest, separator, current, acc, in_quote, escape)
    }
  }
}

fn valid_essence(essence: String) -> Bool {
  case string.split_once(essence, on: "/") {
    Ok(#(type_, subtype)) -> is_token(type_) && is_token(subtype)
    Error(Nil) -> False
  }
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
  segments: List(String),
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
  segment: String,
  strict: Bool,
) -> Result(List(#(String, String)), ParseFailure) {
  case string.split_once(segment, on: "=") {
    Error(Nil) ->
      case strict {
        True -> Error(MalformedParameter(segment: string.trim(segment)))
        False -> Ok(acc)
      }
    Ok(#(name, value)) -> {
      let trimmed_name = string.trim(name)
      let normalized_name = string.lowercase(trimmed_name)
      let normalized_value = value |> string.trim |> unquote_value
      use <- bool.guard(when: normalized_name == "", return: case strict {
        True -> Error(MalformedParameter(segment: string.trim(segment)))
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
        return: Error(InvalidParameterName(name: trimmed_name)),
      )
      case forbidden_control_byte(normalized_value) {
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
fn forbidden_control_byte(value: String) -> Result(Int, Nil) {
  string.to_utf_codepoints(value)
  |> list.find(fn(codepoint) {
    is_forbidden_control(string.utf_codepoint_to_int(codepoint))
  })
  |> result.map(string.utf_codepoint_to_int)
}

fn is_forbidden_control(codepoint: Int) -> Bool {
  case codepoint {
    9 -> False
    127 -> True
    _ if codepoint < 32 -> True
    _ -> False
  }
}

/// Wrap a parameter value for serialisation per RFC 7230 §3.2.6.
fn quote_value(value: String) -> String {
  use <- bool.guard(when: is_token(value), return: value)
  "\"" <> escape_quoted(value, "") <> "\""
}

fn escape_quoted(remaining: String, acc: String) -> String {
  case string.pop_grapheme(remaining) {
    Error(Nil) -> acc
    Ok(#("\"", rest)) -> escape_quoted(rest, acc <> "\\\"")
    Ok(#("\\", rest)) -> escape_quoted(rest, acc <> "\\\\")
    Ok(#(other, rest)) -> escape_quoted(rest, acc <> other)
  }
}

/// Unwrap a parameter value from RFC 7230 §3.2.6 quoted-string form.
fn unquote_value(value: String) -> String {
  use <- bool.guard(
    when: !{ string.starts_with(value, "\"") && string.ends_with(value, "\"") },
    return: value,
  )
  // Reject the lone `"` case (length 1: starts AND ends match the
  // same character, so the slice is empty but we'd otherwise
  // discard the original character).
  use <- bool.guard(when: string.length(value) < 2, return: value)
  let inner = value |> string.drop_start(1) |> string.drop_end(1)
  unescape_quoted(inner, "")
}

fn unescape_quoted(remaining: String, acc: String) -> String {
  case string.pop_grapheme(remaining) {
    Error(Nil) -> acc
    Ok(#("\\", rest)) ->
      case string.pop_grapheme(rest) {
        Ok(#(escaped, after)) -> unescape_quoted(after, acc <> escaped)
        // Trailing lone backslash: keep it as-is.
        Error(Nil) -> acc <> "\\"
      }
    Ok(#(other, rest)) -> unescape_quoted(rest, acc <> other)
  }
}
