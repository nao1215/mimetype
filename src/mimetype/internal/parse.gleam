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
////
//// Splitting, trimming and quoting are in `mimetype/internal/text`.

import gleam/bool
import gleam/list
import gleam/result
import gleam/string
import mimetype/internal/text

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
  case text.split_unquoted(input, on: ";") {
    [] -> Error(Empty)
    [head, ..rest] -> {
      let essence_value = string.lowercase(head)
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

// ---------------------------------------------------------------------------
// Internal helpers
// ---------------------------------------------------------------------------

fn valid_essence(essence: String) -> Bool {
  case string.split_once(essence, on: "/") {
    Ok(#(type_, subtype)) -> text.is_token(type_) && text.is_token(subtype)
    Error(Nil) -> False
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
  case text.split_once(segment, on: "=") {
    Error(Nil) ->
      case strict {
        True -> Error(MalformedParameter(segment:))
        False -> Ok(acc)
      }
    Ok(#(name, value)) -> {
      let normalized_name = string.lowercase(name)
      let normalized_value = text.unquote(value)
      use <- bool.guard(when: normalized_name == "", return: case strict {
        True -> Error(MalformedParameter(segment:))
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
        when: !text.is_token(normalized_name),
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
  use <- bool.guard(when: text.is_token(value), return: value)
  "\"" <> text.escape(value) <> "\""
}
