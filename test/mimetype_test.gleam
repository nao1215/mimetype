import gleam/bit_array
import gleam/list

import gleam/result
import gleeunit
import mimetype

pub fn main() -> Nil {
  gleeunit.main()
}

fn mt(s: String) -> mimetype.MimeType {
  let assert Ok(value) = mimetype.parse(s)
  value
}

fn assert_detects(bytes, mime_type) {
  assert mimetype.detect(bytes)
    |> result.map(mimetype.to_string)
    == Ok(mime_type)
}

fn assert_no_match(bytes) {
  assert mimetype.detect(bytes) == Error(Nil)
}

fn assert_mime(result: Result(mimetype.MimeType, e), expected: String) {
  assert result
    |> result.map(mimetype.to_string)
    == Ok(expected)
}

fn stored_mimetype_zip_archive(mime_type: BitArray) -> BitArray {
  let mime_type_size = bit_array.byte_size(mime_type)

  bit_array.concat([
    // Local file header signature
    <<0x50, 0x4B, 0x03, 0x04>>,
    // Version needed (2), flags (2), compression=stored (2)
    <<0x14, 0x00, 0x00, 0x00, 0x00, 0x00>>,
    // Last mod time (2), last mod date (2)
    <<0x00, 0x00, 0x00, 0x00>>,
    // CRC-32 (4)
    <<0x00, 0x00, 0x00, 0x00>>,
    // Compressed size = mime_type_size (4, little-endian)
    <<mime_type_size, 0x00, 0x00, 0x00>>,
    // Uncompressed size = mime_type_size (4, little-endian)
    <<mime_type_size, 0x00, 0x00, 0x00>>,
    // Filename length = 8 (2, little-endian)
    <<0x08, 0x00>>,
    // Extra field length = 0 (2)
    <<0x00, 0x00>>,
    // Filename: "mimetype"
    <<"mimetype":utf8>>,
    mime_type,
  ])
}

pub fn extension_to_mime_type_normalizes_input_test() {
  mimetype.extension_to_mime_type(".JSON")
  |> assert_mime("application/json")
}

// Issue #139: `.mp4` used to resolve to application/mp4 because the
// alphabetical tiebreak preferred it over video/mp4 even though every
// other resolver (Python mimetypes, jshttp/mime-types, browsers)
// picks video/mp4. The codegen now consults an explicit preference
// map for ambiguous extensions.
pub fn extension_to_mime_type_mp4_test() {
  mimetype.extension_to_mime_type("mp4")
  |> assert_mime("video/mp4")
}

pub fn filename_to_mime_type_mp4_test() {
  mimetype.filename_to_mime_type("a.mp4")
  |> assert_mime("video/mp4")
}

pub fn filename_to_mime_type_mp4_case_insensitive_test() {
  mimetype.filename_to_mime_type("a.MP4")
  |> assert_mime("video/mp4")
}

pub fn extension_to_mime_type_mp4v_test() {
  // mp4v belongs to video/mp4 only — guard against any regression on
  // the disambiguating tiebreak that doesn't touch mp4v's row.
  mimetype.extension_to_mime_type("mp4v")
  |> assert_mime("video/mp4")
}

pub fn extension_to_mime_type_mp4s_unchanged_test() {
  // mp4s is unambiguously application/mp4 in mime-db — the
  // preference map must NOT over-correct and route every mp4* into
  // video/mp4.
  mimetype.extension_to_mime_type("mp4s")
  |> assert_mime("application/mp4")
}

pub fn extension_to_mime_type_m4a_unchanged_test() {
  // Companion ambiguous extension that mime-db already disambiguates
  // as audio/mp4 — regression-guard against the preference map
  // accidentally widening its reach.
  mimetype.extension_to_mime_type("m4a")
  |> assert_mime("audio/mp4")
}

// RFC 9559 registers video/matroska, and detection reports it too.
pub fn extension_to_mime_type_mkv_test() {
  mimetype.extension_to_mime_type("mkv")
  |> assert_mime("video/matroska")
}

pub fn filename_to_mime_type_mkv_test() {
  mimetype.filename_to_mime_type("x.mkv")
  |> assert_mime("video/matroska")
}

pub fn extension_to_mime_type_empty_string_falls_back_to_default_test() {
  assert mimetype.extension_to_mime_type("") == Error(Nil)
}

pub fn extension_to_mime_type_single_dot_falls_back_to_default_test() {
  assert mimetype.extension_to_mime_type(".") == Error(Nil)
}

pub fn extension_to_mime_type_trims_whitespace_test() {
  mimetype.extension_to_mime_type("  json  ")
  |> assert_mime("application/json")
}

pub fn extension_to_mime_type_strips_multiple_leading_dots_test() {
  mimetype.extension_to_mime_type("..json")
  |> assert_mime("application/json")
}

pub fn extension_to_mime_type_falls_back_for_unknown_test() {
  assert mimetype.extension_to_mime_type("totally-unknown-ext") == Error(Nil)
}

// Override-layer mappings (scripts/extension_overrides.json). These
// MIME types live in upstream jshttp/mime-db without an `extensions`
// field (or are community-standard MIMEs not in the IANA registry),
// so the override layer adds the canonical extension mappings.
pub fn extension_to_mime_type_jsonl_override_test() {
  mimetype.extension_to_mime_type("jsonl")
  |> assert_mime("application/jsonl")
}

pub fn extension_to_mime_type_ndjson_override_test() {
  mimetype.extension_to_mime_type("ndjson")
  |> assert_mime("application/x-ndjson")
}

pub fn extension_to_mime_type_strict_returns_ok_for_known_extension_test() {
  mimetype.extension_to_mime_type(".JSON")
  |> assert_mime("application/json")
}

pub fn extension_to_mime_type_strict_returns_error_for_unknown_extension_test() {
  assert mimetype.extension_to_mime_type("totally-unknown-ext") == Error(Nil)
}

pub fn extension_to_mime_type_strict_returns_empty_input_for_blank_test() {
  assert mimetype.extension_to_mime_type("") == Error(Nil)
}

pub fn extension_to_mime_type_strict_returns_empty_input_for_dot_only_test() {
  assert mimetype.extension_to_mime_type(".") == Error(Nil)
}

pub fn mime_type_to_extensions_returns_all_known_extensions_test() {
  assert mimetype.mime_type_to_extensions(mt("image/jpeg"))
    == ["jpg", "jpeg", "jpe"]
}

pub fn mime_type_to_extensions_empty_string_returns_empty_list_test() {
  // parse() rejects empty input, so callers can never pass an empty
  // MimeType to mime_type_to_extensions. The lookup-fallback shape is
  // covered by the unknown-type test below.
  assert mimetype.parse("") == Error(mimetype.EmptyMimeType)
}

pub fn mime_type_to_extensions_unknown_type_returns_empty_list_test() {
  assert mimetype.mime_type_to_extensions(mt("application/x-not-real")) == []
}

// #131: `audio/mp3` is community-standard; the IANA name for the same
// payload is `audio/mpeg`. Both spellings must return the full
// extension set so caller choice of MIME spelling does not silently
// reduce the lookup.

pub fn mime_type_to_extensions_mp3_alias_matches_mpeg_test() {
  let mp3 = mimetype.mime_type_to_extensions(mt("audio/mp3"))
  let mpeg = mimetype.mime_type_to_extensions(mt("audio/mpeg"))
  assert mp3 == mpeg
}

pub fn mime_type_to_extensions_mp3_includes_canonical_set_test() {
  let exts = mimetype.mime_type_to_extensions(mt("audio/mp3"))
  assert list.contains(exts, "mp3")
  assert list.contains(exts, "mpga")
  assert list.contains(exts, "mp2")
}

pub fn mime_type_to_extensions_mp3_alias_test() {
  assert mimetype.mime_type_to_extensions(mt("audio/mp3"))
    == mimetype.mime_type_to_extensions(mt("audio/mpeg"))
}

pub fn mime_type_to_extensions_trims_whitespace_test() {
  assert mimetype.mime_type_to_extensions(mt("  image/jpeg  "))
    == ["jpg", "jpeg", "jpe"]
}

pub fn mime_type_to_extensions_normalizes_case_test() {
  assert mimetype.mime_type_to_extensions(mt("IMAGE/JPEG"))
    == ["jpg", "jpeg", "jpe"]
}

pub fn mime_type_to_extensions_ignores_parameters_test() {
  assert mimetype.mime_type_to_extensions(mt("text/html; charset=utf-8"))
    == ["html", "htm", "shtml"]
}

pub fn extension_to_mime_type_repeated_lookups_are_consistent_test() {
  // Regression for issue #48: the Erlang FFI now caches the lookup tables
  // via persistent_term. Repeated lookups (mixing the same key, different
  // keys, and unknown keys) must keep returning the same answers.
  list.repeat(Nil, 200)
  |> list.each(fn(_) {
    mimetype.extension_to_mime_type(".json")
    |> assert_mime("application/json")
    mimetype.extension_to_mime_type(".png")
    |> assert_mime("image/png")
    assert mimetype.extension_to_mime_type("totally-unknown-ext") == Error(Nil)
  })
}

pub fn mime_type_to_extensions_repeated_lookups_are_consistent_test() {
  // Regression for issue #48: matching coverage on the reverse-lookup map.
  list.repeat(Nil, 200)
  |> list.each(fn(_) {
    assert mimetype.mime_type_to_extensions(mt("image/jpeg"))
      == ["jpg", "jpeg", "jpe"]
    assert mimetype.mime_type_to_extensions(mt("application/json"))
      == ["json", "map"]
    assert mimetype.mime_type_to_extensions(mt("application/x-not-real")) == []
  })
}

pub fn essence_strips_parameters_and_normalizes_case_test() {
  assert mt(" TEXT/HTML ; charset=UTF-8 ")
    |> mimetype.essence
    == "text/html"
}

pub fn parameter_matches_case_insensitively_test() {
  assert mt("text/html; CHARSET=UTF-8; boundary=abc123")
    |> mimetype.parameter("charset")
    == Ok("UTF-8")
}

pub fn parameter_returns_error_for_missing_key_test() {
  assert mt("text/html; charset=UTF-8")
    |> mimetype.parameter("boundary")
    == Error(Nil)
}

pub fn parameter_returns_error_for_blank_key_test() {
  assert mt("text/html; charset=UTF-8")
    |> mimetype.parameter("")
    == Error(Nil)
}

pub fn charset_returns_lowercased_value_test() {
  assert mt("text/html; CHARSET=UTF-8")
    |> mimetype.charset
    == Ok("utf-8")
}

pub fn charset_returns_error_when_missing_test() {
  assert mt("text/html")
    |> mimetype.charset
    == Error(Nil)
}

// #126: an empty parameter value (`charset=` with no token after `=`) is
// not a valid `parameter-value` per the RFC grammar — both `token` and
// `quoted-string` require at least one octet. Collapse it to `Error(Nil)` so
// the `Option(String)` contract ("present means meaningful") holds.

pub fn parameter_returns_error_for_empty_value_test() {
  assert mt("text/plain; charset=")
    |> mimetype.parameter("charset")
    == Error(Nil)
}

pub fn charset_returns_error_for_empty_value_test() {
  assert mt("text/plain; charset=")
    |> mimetype.charset
    == Error(Nil)
}

pub fn parameter_returns_error_for_empty_quoted_value_test() {
  assert mt("text/plain; charset=\"\"")
    |> mimetype.parameter("charset")
    == Error(Nil)
}

// RFC 7230 §3.2.6: parameter values may be expressed as quoted-string
// (DQUOTE qdtext DQUOTE). The surrounding `"` are syntax, not part of
// the value, so the parser must strip them.

pub fn parameter_strips_surrounding_quotes_test() {
  assert mt("text/html; charset=\"utf-8\"")
    |> mimetype.parameter("charset")
    == Ok("utf-8")
}

pub fn charset_strips_surrounding_quotes_test() {
  assert mt("text/html; charset=\"UTF-8\"")
    |> mimetype.charset
    == Ok("utf-8")
}

pub fn parameter_unescapes_backslash_escapes_in_quoted_value_test() {
  // RFC 7230 §3.2.6 quoted-pair: `\X` decodes to `X`. So
  // `name="foo\"bar"` decodes to `foo"bar`.
  assert mt("multipart/form-data; boundary=\"foo\\\"bar\"")
    |> mimetype.parameter("boundary")
    == Ok("foo\"bar")
}

pub fn parameter_unescapes_double_backslash_test() {
  // `\\` decodes to a single `\`.
  assert mt("text/plain; charset=\"a\\\\b\"")
    |> mimetype.parameter("charset")
    == Ok("a\\b")
}

pub fn parameter_token_value_unchanged_test() {
  // Token-form (no surrounding quotes) values pass through unchanged.
  assert mt("text/html; charset=utf-8")
    |> mimetype.parameter("charset")
    == Ok("utf-8")
}

pub fn parse_then_to_string_then_parse_quoted_value_round_trips_test() {
  // After this fix, the round-trip parameter value is stable —
  // previously the value would gain literal `"` quotes on each round
  // and `to_string` would re-emit them, so the second parse would
  // see `"\"utf-8\""` and so on.
  let assert Ok(mt1) = mimetype.parse("text/html; charset=\"utf-8\"")
  let serialised = mimetype.to_string(mt1)
  let assert Ok(mt2) = mimetype.parse(serialised)
  assert mimetype.parameter(mt2, "charset") == Ok("utf-8")
}

pub fn to_string_quotes_value_with_semicolon_test() {
  // #93: parameter values containing `;` must be quoted on output, or
  // a re-parse would split the value at the `;`.
  let assert Ok(mt1) = mimetype.parse("application/json; payload=\"a;b\"")
  let serialised = mimetype.to_string(mt1)
  let assert Ok(mt2) = mimetype.parse(serialised)
  assert mimetype.parameter(mt2, "payload") == Ok("a;b")
}

pub fn to_string_quotes_value_with_whitespace_test() {
  // RFC 7230 token disallows whitespace; a value with a space must be
  // wrapped in quoted-string so the round-trip preserves it.
  let assert Ok(mt1) = mimetype.parse("application/json; tag=\"hello world\"")
  let serialised = mimetype.to_string(mt1)
  let assert Ok(mt2) = mimetype.parse(serialised)
  assert mimetype.parameter(mt2, "tag") == Ok("hello world")
}

pub fn to_string_escapes_inner_quote_test() {
  // Inner `"` in a value must be backslash-escaped so the closing `"`
  // delimiter isn't confused with a literal one inside the value.
  let assert Ok(mt1) = mimetype.parse("application/json; tag=\"a\\\"b\"")
  let serialised = mimetype.to_string(mt1)
  let assert Ok(mt2) = mimetype.parse(serialised)
  assert mimetype.parameter(mt2, "tag") == Ok("a\"b")
}

pub fn to_string_escapes_inner_backslash_test() {
  // Inner `\` must be doubled or it would consume the following byte
  // on re-parse via `unquote_value`.
  let assert Ok(mt1) = mimetype.parse("application/json; tag=\"a\\\\b\"")
  let serialised = mimetype.to_string(mt1)
  let assert Ok(mt2) = mimetype.parse(serialised)
  assert mimetype.parameter(mt2, "tag") == Ok("a\\b")
}

pub fn to_string_quotes_empty_parameter_value_test() {
  // Empty value is not a valid token (`1*tchar`), so on serialisation
  // the parameter is emitted as the empty quoted-string `""`. The
  // round-trip survives, but `parameter` collapses the empty value
  // to `Error(Nil)` per #126 (an empty `parameter-value` is not legal in the
  // RFC grammar; `Some(_)` is reserved for meaningful content).
  let assert Ok(mt1) = mimetype.parse("application/json; tag=\"\"")
  let serialised = mimetype.to_string(mt1)
  let assert Ok(mt2) = mimetype.parse(serialised)
  assert mimetype.parameter(mt2, "tag") == Error(Nil)
}

pub fn to_string_leaves_token_value_unquoted_test() {
  // Token-valid values (alphanum + safe punctuation) must pass through
  // without gaining quotes — the common `charset=utf-8` shape stays
  // identical to the input.
  let assert Ok(mt1) = mimetype.parse("text/html; charset=utf-8")
  assert mimetype.to_string(mt1) == "text/html; charset=utf-8"
}

pub fn parameter_duplicate_name_first_wins_test() {
  // #94 (a): when the input carries the same parameter name twice,
  // `parameter` returns the FIRST occurrence. Pinned in the
  // docstring; this test guards against a future regression flipping
  // the rule to "last wins" silently.
  let assert Ok(mt) = mimetype.parse("text/plain; charset=utf-8; charset=ascii")
  assert mimetype.parameter(mt, "charset") == Ok("utf-8")
}

pub fn parameter_lookup_key_case_insensitive_test() {
  // #94 (b): the lookup key is lowercased before matching, and stored
  // names are also lowercased at parse time, so a mixed-case key
  // resolves a mixed-case stored name. Value case is preserved.
  let assert Ok(mt) = mimetype.parse("text/plain; CHARSET=UTF-8")
  assert mimetype.parameter(mt, "CharSet") == Ok("UTF-8")
}

pub fn parameter_strips_surrounding_whitespace_on_value_test() {
  // #94 (c): whitespace AROUND a token value is stripped at parse
  // time. `string.trim` is symmetric, so leading and trailing
  // whitespace are both removed.
  let assert Ok(mt) = mimetype.parse("text/plain; charset=  utf-8  ")
  assert mimetype.parameter(mt, "charset") == Ok("utf-8")
}

pub fn parameter_preserves_internal_whitespace_in_quoted_value_test() {
  // #94 (c, continued): whitespace INSIDE a quoted-string is part of
  // the value and must NOT be collapsed or trimmed. This complements
  // the trimming rule above — the two together define what
  // "surrounding whitespace stripped" means.
  let assert Ok(mt) = mimetype.parse("text/plain; description=\"hello world\"")
  assert mimetype.parameter(mt, "description") == Ok("hello world")
}

pub fn parameter_lone_quote_passes_through_test() {
  // A bare `"` (length 1) is malformed per RFC 7230 — pass through
  // unchanged so the parser stays tolerant.
  assert mt("text/html; charset=\"")
    |> mimetype.parameter("charset")
    == Ok("\"")
}

pub fn parameter_unmatched_leading_quote_passes_through_test() {
  // `"utf-8` (no trailing `"`) — pass through unchanged.
  assert mt("text/html; charset=\"utf-8")
    |> mimetype.parameter("charset")
    == Ok("\"utf-8")
}

pub fn parse_rejects_whitespace_in_type_test() {
  assert mimetype.parse("text /html")
    == Error(mimetype.InvalidMimeType("text /html"))
}

pub fn parse_rejects_whitespace_in_subtype_prefix_test() {
  assert mimetype.parse("text/ html")
    == Error(mimetype.InvalidMimeType("text/ html"))
}

pub fn parse_rejects_whitespace_inside_subtype_test() {
  assert mimetype.parse("text/ht ml")
    == Error(mimetype.InvalidMimeType("text/ht ml"))
}

pub fn parse_rejects_control_character_in_essence_test() {
  assert mimetype.parse("text/ht\tml")
    == Error(mimetype.InvalidMimeType("text/ht\tml"))
}

// Issue #100: parameter values must reject ASCII control bytes that
// are valid in neither `token` nor `quoted-string` per RFC 7231
// §3.1.1.1. Allowed: HTAB (0x09) inside a quoted-string. Rejected:
// 0x00-0x08, 0x0A-0x1F, 0x7F.

pub fn parse_rejects_nul_byte_in_parameter_value_test() {
  assert mimetype.parse("text/html; charset=\u{0000}")
    == Error(mimetype.InvalidParameterValue(parameter: "charset", byte: 0))
}

pub fn parse_rejects_soh_byte_in_parameter_value_test() {
  // 0x01 SOH inside an unquoted parameter value.
  assert mimetype.parse("text/html; charset=\u{0001}\u{0002}")
    == Error(mimetype.InvalidParameterValue(parameter: "charset", byte: 1))
}

pub fn parse_rejects_unit_separator_in_quoted_value_test() {
  // 0x1F US — control byte permitted in neither token nor
  // quoted-string. Even inside quotes the parser must reject.
  assert mimetype.parse("text/html; charset=\"utf-\u{001F}-8\"")
    == Error(mimetype.InvalidParameterValue(parameter: "charset", byte: 0x1F))
}

pub fn parse_rejects_del_byte_in_parameter_value_test() {
  assert mimetype.parse("text/html; charset=u\u{007F}f-8")
    == Error(mimetype.InvalidParameterValue(parameter: "charset", byte: 0x7F))
}

pub fn parse_accepts_htab_inside_quoted_value_test() {
  // HTAB (0x09) is the one control byte allowed inside a
  // quoted-string per RFC 7230 §3.2.6. The parameter value should
  // round-trip with the tab preserved.
  let assert Ok(mt) = mimetype.parse("text/html; description=\"a\u{0009}b\"")
  assert mt
    |> mimetype.parameter("description")
    == Ok("a\u{0009}b")
}

pub fn parse_rejects_lf_byte_in_quoted_parameter_value_test() {
  // 0x0A LF — would be the headline CRLF-injection footgun.
  assert mimetype.parse("text/html; charset=\"u\u{000A}tf-8\"")
    == Error(mimetype.InvalidParameterValue(parameter: "charset", byte: 0x0A))
}

pub fn parse_error_reports_first_offending_parameter_test() {
  // When two parameters both contain forbidden bytes, the diagnostic
  // names the FIRST one in input order. Pin this so a future change
  // to the iteration order surfaces here instead of as a flaky
  // diagnostic message.
  assert mimetype.parse("text/html; first=\u{0001}; second=\u{0002}")
    == Error(mimetype.InvalidParameterValue(parameter: "first", byte: 1))
}

// Issue #119: parameter names must be valid RFC 9110 §5.6.6 / RFC
// 7230 §3.2.6 tokens. Whitespace (SP, HTAB) and other non-tchar
// codepoints are not allowed; previously the parser accepted them
// and round-tripped the malformed name through `to_string`, which
// would emit a Content-Type header that RFC-strict receivers drop
// the parameter from.

pub fn parse_rejects_space_in_parameter_name_test() {
  assert mimetype.parse("application/json; chars et=utf-8")
    == Error(mimetype.InvalidParameterName(name: "chars et"))
}

pub fn parse_rejects_htab_in_parameter_name_test() {
  assert mimetype.parse("application/json; cha\u{0009}rset=utf-8")
    == Error(mimetype.InvalidParameterName(name: "cha\u{0009}rset"))
}

pub fn parse_rejects_multiple_spaces_in_parameter_name_test() {
  assert mimetype.parse("application/json; ch a r set=utf-8")
    == Error(mimetype.InvalidParameterName(name: "ch a r set"))
}

pub fn parse_rejects_non_token_punctuation_in_parameter_name_test() {
  // Parentheses are HTTP separators and must be rejected as part of a
  // parameter name even though they appear elsewhere in MIME wire
  // formats.
  assert mimetype.parse("application/json; (charset)=utf-8")
    == Error(mimetype.InvalidParameterName(name: "(charset)"))
}

pub fn parse_accepts_token_specials_in_parameter_name_test() {
  // Every tchar specials character is a valid token codepoint per
  // RFC 7230 §3.2.6 and must round-trip through parse / to_string.
  let assert Ok(mt) =
    mimetype.parse("application/json; weird!#$%&'*+-.^_`|~=utf-8")
  assert mt
    |> mimetype.parameter("weird!#$%&'*+-.^_`|~")
    == Ok("utf-8")
}

pub fn parse_first_invalid_parameter_name_short_circuits_test() {
  // The first non-token parameter name in input order is reported;
  // later parameters (even with their own problems) don't matter.
  assert mimetype.parse("application/json; bad name=utf-8; charset=\u{0001}")
    == Error(mimetype.InvalidParameterName(name: "bad name"))
}

pub fn parse_accepts_valid_token_essence_test() {
  // Tokens with all the printable-ASCII tchar specials must still pass.
  let assert Ok(mt) = mimetype.parse("application/vnd.api+json")
  assert mt
    |> mimetype.essence
    == "application/vnd.api+json"
}

pub fn parse_keeps_semicolon_inside_quoted_value_test() {
  let assert Ok(mt) =
    mimetype.parse("application/json; description=\"a; b\"; charset=utf-8")
  assert mt
    |> mimetype.parameter("description")
    == Ok("a; b")
  assert mt
    |> mimetype.parameter("charset")
    == Ok("utf-8")
}

pub fn parse_keeps_equals_inside_quoted_value_test() {
  let assert Ok(mt) = mimetype.parse("text/plain; key=\"k=v\"")
  assert mt
    |> mimetype.parameter("key")
    == Ok("k=v")
}

pub fn parse_quoted_string_with_escaped_quote_test() {
  let assert Ok(mt) = mimetype.parse("text/plain; key=\"a\\\"b; c\"")
  assert mt
    |> mimetype.parameter("key")
    == Ok("a\"b; c")
}

pub fn parse_unquoted_value_split_unchanged_test() {
  // Sanity: previously-correct, fully unquoted parameter lists must
  // keep parsing as before — the new splitter is only special inside
  // quoted-strings.
  let assert Ok(mt) = mimetype.parse("text/html; charset=utf-8; boundary=---")
  assert mt
    |> mimetype.parameter("charset")
    == Ok("utf-8")
  assert mt
    |> mimetype.parameter("boundary")
    == Ok("---")
}

pub fn family_predicates_use_essence_test() {
  assert mimetype.is_image(mt("IMAGE/PNG; version=1"))

  assert mimetype.is_text(mt("text/html; charset=utf-8"))

  assert mimetype.is_audio(mt("audio/mpeg"))

  assert mimetype.is_video(mt("video/mp4"))

  // application/json is text-treatable per RFC 8259 §8.1.
  assert !mimetype.is_image(mt("application/json"))
}

// #129: `is_text` should recognise JSON-family and `+xml`-suffix types
// as text-treatable. RFC 8259 §8.1 (JSON must be UTF-8/16/32 encoded)
// and the XML 1.0 specs mean these payloads are inherently text — log
// viewers, editors, and HTTP intermediaries all treat them that way.

pub fn is_text_application_json_test() {
  assert mimetype.is_text(mt("application/json"))
}

pub fn is_text_ld_plus_json_test() {
  assert mimetype.is_text(mt("application/ld+json"))
}

pub fn is_text_hal_plus_json_test() {
  assert mimetype.is_text(mt("application/hal+json"))
}

pub fn is_text_manifest_plus_json_test() {
  assert mimetype.is_text(mt("application/manifest+json"))
}

pub fn is_text_xhtml_plus_xml_test() {
  assert mimetype.is_text(mt("application/xhtml+xml"))
}

pub fn is_text_svg_plus_xml_test() {
  assert mimetype.is_text(mt("image/svg+xml"))
}

pub fn is_text_application_xml_test() {
  assert mimetype.is_text(mt("application/xml"))
}

pub fn is_text_application_javascript_test() {
  assert mimetype.is_text(mt("application/javascript"))
}

pub fn is_text_binary_image_returns_false_test() {
  assert !mimetype.is_text(mt("image/png"))
}

pub fn is_text_application_octet_stream_returns_false_test() {
  assert !mimetype.is_text(mt("application/octet-stream"))
}

pub fn extension_and_mime_mapping_roundtrip_test() {
  ["json", "png", "jpg", "pdf", "html", "css", "js", "svg", "zip", "mp3"]
  |> list.each(fn(extension) {
    let mime_type = {
      mimetype.extension_to_mime_type(extension)
      |> result.unwrap(mimetype.octet_stream)
    }

    assert mimetype.mime_type_to_extensions(mime_type)
      |> list.contains(extension)
  })
}

pub fn filename_to_mime_type_empty_string_falls_back_to_default_test() {
  assert mimetype.filename_to_mime_type("") == Error(Nil)
}

pub fn filename_to_mime_type_without_extension_falls_back_to_default_test() {
  assert mimetype.filename_to_mime_type("README") == Error(Nil)
}

pub fn filename_to_mime_type_detects_pdf_test() {
  mimetype.filename_to_mime_type("document.pdf")
  |> assert_mime("application/pdf")
}

pub fn filename_to_mime_type_strict_returns_ok_for_known_filename_test() {
  mimetype.filename_to_mime_type("document.pdf")
  |> assert_mime("application/pdf")
}

pub fn filename_to_mime_type_strict_returns_empty_input_without_extension_test() {
  assert mimetype.filename_to_mime_type("README") == Error(Nil)
}

pub fn filename_to_mime_type_strict_returns_unknown_extension_test() {
  assert mimetype.filename_to_mime_type("notes.totally-unknown-ext")
    == Error(Nil)
}

pub fn filename_to_mime_type_uses_last_extension_test() {
  mimetype.filename_to_mime_type("/tmp/archive.tar.gz")
  |> assert_mime("application/gzip")
}

pub fn filename_to_mime_type_ignores_query_string_test() {
  mimetype.filename_to_mime_type("file.pdf?v=2")
  |> assert_mime("application/pdf")
}

pub fn filename_to_mime_type_ignores_fragment_test() {
  mimetype.filename_to_mime_type("file.pdf#page=5")
  |> assert_mime("application/pdf")
}

pub fn filename_to_mime_type_supports_windows_paths_test() {
  mimetype.filename_to_mime_type("C:\\Users\\file.json")
  |> assert_mime("application/json")
}

pub fn filename_to_mime_type_trailing_slash_falls_back_to_default_test() {
  assert mimetype.filename_to_mime_type("/path/to/") == Error(Nil)
}

pub fn filename_to_mime_type_ignores_hidden_file_without_extension_test() {
  assert mimetype.filename_to_mime_type(".gitignore") == Error(Nil)
}

pub fn detect_png_test() {
  assert_detects(
    <<0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A>>,
    "image/png",
  )
}

pub fn detect_jpeg_test() {
  assert_detects(<<0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10>>, "image/jpeg")
}

pub fn detect_gif_test() {
  assert_detects(<<"GIF89a":utf8>>, "image/gif")
}

pub fn detect_pdf_test() {
  assert_detects(<<"%PDF-1.7":utf8>>, "application/pdf")
}

pub fn detect_rtf_minimal_test() {
  // `{\rtf1` is the minimal valid RTF header — every RTF document
  // begins with `{\rtfN` where `N` is an ASCII digit.
  assert_detects(<<"{\\rtf1":utf8>>, "application/rtf")
}

pub fn detect_rtf_with_charset_test() {
  // Realistic RTF preamble with the `\ansi` charset declaration that
  // follows the version digit.
  assert_detects(<<"{\\rtf1\\ansi\\deff0":utf8>>, "application/rtf")
}

pub fn detect_rtf_version_zero_test() {
  // Spec allows any digit after `\rtf`; verify version `0` works
  // even though `1` is the only widely-deployed value.
  assert_detects(<<"{\\rtf0":utf8>>, "application/rtf")
}

pub fn detect_rtf_version_nine_test() {
  assert_detects(<<"{\\rtf9":utf8>>, "application/rtf")
}

pub fn detect_rtf_must_have_digit_test() {
  // Not RTF — header is missing the version digit. Falls through to
  // the plain-text heuristic.
  assert {
      mimetype.detect(<<"{\\rtfX":utf8>>)
      |> result.unwrap(mimetype.octet_stream)
    }
    |> mimetype.essence
    != "application/rtf"
}

pub fn detect_rtf_partial_prefix_is_not_rtf_test() {
  // Five bytes is one short of the version digit; the rule requires
  // at least 6 bytes so we don't accept truncated headers.
  assert {
      mimetype.detect(<<"{\\rtf":utf8>>) |> result.unwrap(mimetype.octet_stream)
    }
    |> mimetype.essence
    != "application/rtf"
}

pub fn detect_zip_test() {
  assert_detects(<<0x50, 0x4B, 0x03, 0x04, 20, 0, 0, 0>>, "application/zip")
}

pub fn detect_wav_test() {
  assert_detects(<<"RIFF":utf8, 0, 0, 0, 0, "WAVE":utf8>>, "audio/wav")
}

pub fn detect_webp_test() {
  assert_detects(<<"RIFF":utf8, 0, 0, 0, 0, "WEBP":utf8>>, "image/webp")
}

pub fn detect_avi_test() {
  assert_detects(<<"RIFF":utf8, 0, 0, 0, 0, "AVI ":utf8>>, "video/x-msvideo")
}

pub fn detect_aiff_test() {
  assert_detects(<<"FORM":utf8, 0, 0, 0, 0, "AIFF":utf8>>, "audio/x-aiff")
}

pub fn detect_bmp_test() {
  assert_detects(<<"BM":utf8, 0, 0, 0, 0, 0, 0, 0, 0>>, "image/bmp")
}

pub fn detect_tiff_variants_test() {
  assert_detects(<<0x49, 0x49, 0x2A, 0x00>>, "image/tiff")
  assert_detects(<<0x4D, 0x4D, 0x00, 0x2A>>, "image/tiff")
}

pub fn detect_ico_test() {
  assert_detects(<<0x00, 0x00, 0x01, 0x00>>, "image/vnd.microsoft.icon")
}

pub fn detect_sqlite_test() {
  assert_detects(<<"SQLite format 3":utf8, 0>>, "application/vnd.sqlite3")
}

pub fn detect_strict_returns_ok_for_known_signature_test() {
  mimetype.detect(<<0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A>>)
  |> assert_mime("image/png")
}

pub fn detect_strict_returns_empty_input_for_zero_bytes_test() {
  assert mimetype.detect(<<>>) == Error(Nil)
}

pub fn detect_strict_returns_no_match_for_unknown_signature_test() {
  // No signature matches, and the NUL byte rules out text.
  assert mimetype.detect(<<0xFF, 0x00>>) == Error(Nil)
}

pub fn detect_archive_and_compression_formats_test() {
  assert_detects(<<0x50, 0x4B, 0x05, 0x06>>, "application/zip")
  assert_detects(<<0x50, 0x4B, 0x07, 0x08>>, "application/zip")
  assert_detects(<<0x1F, 0x8B>>, "application/gzip")
  assert_detects(<<"BZh":utf8, 0x39>>, "application/x-bzip2")
  assert_detects(<<0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00>>, "application/x-xz")
  assert_detects(
    <<0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C>>,
    "application/x-7z-compressed",
  )
  assert_detects(
    <<0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00>>,
    "application/vnd.rar",
  )
  assert_detects(
    <<0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00>>,
    "application/vnd.rar",
  )
  assert_detects(
    <<"MSCF":utf8, 0, 0, 0, 0>>,
    "application/vnd.ms-cab-compressed",
  )
  assert_detects(<<0x22, 0xB5, 0x2F, 0xFD>>, "application/zstd")
  assert_detects(<<0x50, 0x2A, 0x4D, 0x18>>, "application/zstd")
}

pub fn detect_epub_test() {
  // EPUB: ZIP with "mimetype" as first entry containing "application/epub+zip"
  // Local file header: PK\x03\x04 + 22 bytes header + filename + data
  let epub = stored_mimetype_zip_archive(<<"application/epub+zip":utf8>>)
  assert_detects(epub, "application/epub+zip")
}

pub fn detect_odt_test() {
  let odt =
    stored_mimetype_zip_archive(<<
      "application/vnd.oasis.opendocument.text":utf8,
    >>)
  assert_detects(odt, "application/vnd.oasis.opendocument.text")
}

pub fn detect_ods_test() {
  let ods =
    stored_mimetype_zip_archive(<<
      "application/vnd.oasis.opendocument.spreadsheet":utf8,
    >>)
  assert_detects(ods, "application/vnd.oasis.opendocument.spreadsheet")
}

pub fn detect_odp_test() {
  let odp =
    stored_mimetype_zip_archive(<<
      "application/vnd.oasis.opendocument.presentation":utf8,
    >>)
  assert_detects(odp, "application/vnd.oasis.opendocument.presentation")
}

pub fn detect_docx_test() {
  // DOCX: ZIP with [Content_Types].xml and word/ entry
  let docx =
    bit_array.concat([
      // Entry 1: [Content_Types].xml (stored, 0 bytes data for test)
      <<0x50, 0x4B, 0x03, 0x04>>,
      <<0x14, 0x00, 0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      // Filename length = 19
      <<0x13, 0x00>>,
      <<0x00, 0x00>>,
      <<"[Content_Types].xml":utf8>>,
      // Entry 2: word/document.xml
      <<0x50, 0x4B, 0x03, 0x04>>,
      <<0x14, 0x00, 0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      // Filename length = 17
      <<0x11, 0x00>>,
      <<0x00, 0x00>>,
      <<"word/document.xml":utf8>>,
    ])
  assert_detects(
    docx,
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  )
}

pub fn detect_xlsx_test() {
  // XLSX: ZIP with [Content_Types].xml and xl/ entry
  let xlsx =
    bit_array.concat([
      // Entry 1: [Content_Types].xml
      <<0x50, 0x4B, 0x03, 0x04>>,
      <<0x14, 0x00, 0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x13, 0x00>>,
      <<0x00, 0x00>>,
      <<"[Content_Types].xml":utf8>>,
      // Entry 2: xl/workbook.xml
      <<0x50, 0x4B, 0x03, 0x04>>,
      <<0x14, 0x00, 0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      // Filename length = 15
      <<0x0F, 0x00>>,
      <<0x00, 0x00>>,
      <<"xl/workbook.xml":utf8>>,
    ])
  assert_detects(
    xlsx,
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  )
}

pub fn detect_pptx_test() {
  // PPTX: ZIP with [Content_Types].xml and ppt/ entry
  let pptx =
    bit_array.concat([
      // Entry 1: [Content_Types].xml
      <<0x50, 0x4B, 0x03, 0x04>>,
      <<0x14, 0x00, 0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x13, 0x00>>,
      <<0x00, 0x00>>,
      <<"[Content_Types].xml":utf8>>,
      // Entry 2: ppt/presentation.xml
      <<0x50, 0x4B, 0x03, 0x04>>,
      <<0x14, 0x00, 0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      // Filename length = 20
      <<0x14, 0x00>>,
      <<0x00, 0x00>>,
      <<"ppt/presentation.xml":utf8>>,
    ])
  assert_detects(
    pptx,
    "application/vnd.openxmlformats-officedocument.presentationml.presentation",
  )
}

pub fn detect_jar_test() {
  // JAR: ZIP with META-INF/MANIFEST.MF
  let jar =
    bit_array.concat([
      <<0x50, 0x4B, 0x03, 0x04>>,
      <<0x14, 0x00, 0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      // Filename length = 20
      <<0x14, 0x00>>,
      <<0x00, 0x00>>,
      <<"META-INF/MANIFEST.MF":utf8>>,
    ])
  assert_detects(jar, "application/java-archive")
}

pub fn detect_apk_test() {
  // APK: ZIP with AndroidManifest.xml
  let apk =
    bit_array.concat([
      <<0x50, 0x4B, 0x03, 0x04>>,
      <<0x14, 0x00, 0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      // Filename length = 19
      <<0x13, 0x00>>,
      <<0x00, 0x00>>,
      <<"AndroidManifest.xml":utf8>>,
    ])
  assert_detects(apk, "application/vnd.android.package-archive")
}

pub fn detect_generic_zip_test() {
  // Plain ZIP with no recognized entries falls back to application/zip
  let zip =
    bit_array.concat([
      <<0x50, 0x4B, 0x03, 0x04>>,
      <<0x14, 0x00, 0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      // Filename length = 8
      <<0x08, 0x00>>,
      <<0x00, 0x00>>,
      <<"test.txt":utf8>>,
    ])
  assert_detects(zip, "application/zip")
}

pub fn detect_zip_truncated_to_header_only_test() {
  // Only the 4-byte ZIP header — still recognized as ZIP
  assert_detects(<<0x50, 0x4B, 0x03, 0x04>>, "application/zip")
}

pub fn detect_ole_word_test() {
  // CFB header + padding + "WordDocument" in UTF-16LE
  let header = <<0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1>>
  let padding = <<0:size({ 100 * 8 })>>
  let marker = <<
    0x57, 0x00, 0x6F, 0x00, 0x72, 0x00, 0x64, 0x00, 0x44, 0x00, 0x6F, 0x00, 0x63,
    0x00, 0x75, 0x00, 0x6D, 0x00, 0x65, 0x00, 0x6E, 0x00, 0x74, 0x00,
  >>
  let bytes = bit_array.concat([header, padding, marker])
  assert_detects(bytes, "application/msword")
}

pub fn detect_ole_excel_workbook_test() {
  // CFB header + padding + "Workbook" in UTF-16LE
  let header = <<0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1>>
  let padding = <<0:size({ 100 * 8 })>>
  let marker = <<
    0x57, 0x00, 0x6F, 0x00, 0x72, 0x00, 0x6B, 0x00, 0x62, 0x00, 0x6F, 0x00, 0x6F,
    0x00, 0x6B, 0x00,
  >>
  let bytes = bit_array.concat([header, padding, marker])
  assert_detects(bytes, "application/vnd.ms-excel")
}

pub fn detect_ole_excel_book_test() {
  // CFB header + padding + "Book" in UTF-16LE (older format)
  let header = <<0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1>>
  let padding = <<0:size({ 200 * 8 })>>
  let marker = <<0x42, 0x00, 0x6F, 0x00, 0x6F, 0x00, 0x6B, 0x00>>
  let bytes = bit_array.concat([header, padding, marker])
  assert_detects(bytes, "application/vnd.ms-excel")
}

pub fn detect_ole_powerpoint_test() {
  // CFB header + padding + "PowerPoint Document" in UTF-16LE
  let header = <<0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1>>
  let padding = <<0:size({ 100 * 8 })>>
  let marker = <<
    0x50, 0x00, 0x6F, 0x00, 0x77, 0x00, 0x65, 0x00, 0x72, 0x00, 0x50, 0x00, 0x6F,
    0x00, 0x69, 0x00, 0x6E, 0x00, 0x74, 0x00, 0x20, 0x00, 0x44, 0x00, 0x6F, 0x00,
    0x63, 0x00, 0x75, 0x00, 0x6D, 0x00, 0x65, 0x00, 0x6E, 0x00, 0x74, 0x00,
  >>
  let bytes = bit_array.concat([header, padding, marker])
  assert_detects(bytes, "application/vnd.ms-powerpoint")
}

pub fn detect_ole_cfb_generic_test() {
  // CFB header only, no recognized stream names
  let header = <<0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1>>
  let padding = <<0:size({ 500 * 8 })>>
  let bytes = bit_array.concat([header, padding])
  assert_detects(bytes, "application/x-ole-storage")
}

pub fn detect_ole_truncated_header_falls_back_test() {
  // Less than 8 bytes — should not match CFB
  assert_no_match(<<0xD0, 0xCF, 0x11, 0xE0>>)
}

pub fn detect_ole_word_marker_in_non_cfb_no_match_test() {
  // "WordDocument" marker without CFB header should not match Word
  let non_cfb = <<0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00>>
  let marker = <<
    0x57, 0x00, 0x6F, 0x00, 0x72, 0x00, 0x64, 0x00, 0x44, 0x00, 0x6F, 0x00, 0x63,
    0x00, 0x75, 0x00, 0x6D, 0x00, 0x65, 0x00, 0x6E, 0x00, 0x74, 0x00,
  >>
  let bytes = bit_array.concat([non_cfb, marker])
  assert { mimetype.detect(bytes) |> result.unwrap(mimetype.octet_stream) }
    |> mimetype.to_string
    != "application/msword"
}

pub fn detect_runtime_and_container_formats_test() {
  assert_detects(<<0x00, 0x61, 0x73, 0x6D>>, "application/wasm")
  assert_detects(<<0x7F, 0x45, 0x4C, 0x46>>, "application/x-elf")
  assert_detects(<<"PAR1":utf8>>, "application/vnd.apache.parquet")
  assert_detects(<<"OggS":utf8>>, "application/ogg")
  // WebM/Matroska detection now requires the EBML DocType element, not just
  // the EBML magic — see `detect_webm_test` and `detect_matroska_test`.
}

pub fn detect_audio_formats_test() {
  assert_detects(<<"ID3":utf8, 0x03, 0x00>>, "audio/mpeg")
  assert_detects(<<0xFF, 0xFB, 0x90>>, "audio/mpeg")
  assert_detects(<<"fLaC":utf8, 0x00, 0x00, 0x00, 0x22>>, "audio/flac")
  assert_detects(<<"MThd":utf8>>, "audio/midi")
}

pub fn detect_empty_bytes_falls_back_to_default_test() {
  assert_no_match(<<>>)
}

pub fn detect_png_signature_prefix_is_not_png_test() {
  // 0x89 is not a binary data byte, so a lone one is text.
  assert_detects(<<0x89>>, "text/plain")
  assert_no_match(<<0x89, "PNG":utf8, 0x0D, 0x0A, 0x1A>>)
}

pub fn detect_single_gif_byte_classified_as_text_test() {
  // After #20, single ASCII byte falls through to the text/plain heuristic.
  assert_detects(<<"G":utf8>>, "text/plain")
}

pub fn detect_tar_boundary_does_not_false_positive_before_offset_test() {
  assert_no_match(<<0:size({ 256 * 8 })>>)
}

pub fn detect_tar_via_offset_signature_test() {
  let bytes = <<0:size({ 257 * 8 }), 0x75, 0x73, 0x74, 0x61, 0x72, 0:size(64)>>
  assert_detects(bytes, "application/x-tar")
}

pub fn detect_incomplete_mp4_brand_falls_back_to_default_test() {
  assert_no_match(<<0:size(32), "ftyp":utf8>>)
}

pub fn detect_partial_mp4_brand_falls_back_to_default_test() {
  // 11 bytes: ftyp at 4-7 plus only 3 of the 4 brand bytes. The catch-all
  // requires `byte_size >= 12`, so this must not match video/mp4.
  assert_no_match(<<0:size(32), "ftyp":utf8, "abc":utf8>>)
}

pub fn detect_mp4_family_formats_test() {
  assert_detects(<<0:size(32), "ftyp":utf8, "avif":utf8>>, "image/avif")
  assert_detects(<<0:size(32), "ftyp":utf8, "heic":utf8>>, "image/heic")
  assert_detects(<<0:size(32), "ftyp":utf8, "M4A ":utf8>>, "audio/mp4")
  assert_detects(<<0:size(32), "ftyp":utf8, "qt  ":utf8>>, "video/quicktime")
  assert_detects(<<0:size(32), "ftyp":utf8, "isom":utf8>>, "video/mp4")
}

pub fn detect_mp4_recognizes_extra_iso_bmff_brands_test() {
  // Brands not previously enumerated are now classified as video/mp4 via the
  // ftyp catch-all (issue #49). The brand bytes are arbitrary 4-byte tokens,
  // so brands beyond the well-known set should also resolve to video/mp4.
  assert_detects(<<0:size(32), "ftyp":utf8, "M4V ":utf8>>, "video/mp4")
  assert_detects(<<0:size(32), "ftyp":utf8, "f4v ":utf8>>, "video/mp4")
  assert_detects(<<0:size(32), "ftyp":utf8, "MSNV":utf8>>, "video/mp4")
  assert_detects(<<0:size(32), "ftyp":utf8, "dash":utf8>>, "video/mp4")
  assert_detects(<<0:size(32), "ftyp":utf8, "mp71":utf8>>, "video/mp4")
  assert_detects(<<0:size(32), "ftyp":utf8, "XYZQ":utf8>>, "video/mp4")
}

pub fn detect_mp4_specific_brands_take_precedence_over_catch_all_test() {
  // The image/heic, image/avif and audio/mp4 brand mappings still win
  // against the ftyp catch-all because the specific signatures are evaluated
  // first.
  assert_detects(<<0:size(32), "ftyp":utf8, "heix":utf8>>, "image/heic")
  assert_detects(
    <<0:size(32), "ftyp":utf8, "hevc":utf8>>,
    "image/heic-sequence",
  )
  assert_detects(<<0:size(32), "ftyp":utf8, "avis":utf8>>, "image/avif")
  assert_detects(<<0:size(32), "ftyp":utf8, "M4B ":utf8>>, "audio/mp4")
  assert_detects(<<0:size(32), "ftyp":utf8, "M4P ":utf8>>, "audio/mp4")
}

pub fn detect_near_miss_signatures_fall_back_to_default_test() {
  // ASCII near-miss falls through to text/plain after #20.
  assert_detects(<<"GIF87b":utf8>>, "text/plain")
  assert_no_match(<<0x50, 0x4B, 0x00, 0x00>>)
  assert_no_match(<<0xFF, 0xD8, 0x00>>)
}

pub fn detect_with_extension_prefers_magic_over_conflicting_extension_test() {
  mimetype.detect_with_extension(
    <<0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A>>,
    "txt",
  )
  |> assert_mime("image/png")
}

pub fn detect_with_extension_falls_back_when_magic_is_unknown_test() {
  mimetype.detect_with_extension(<<1, 2, 3, 4>>, "csv")
  |> assert_mime("text/csv")
}

pub fn detect_with_extension_falls_back_to_default_for_unknown_extension_test() {
  assert mimetype.detect_with_extension(<<1, 2, 3, 4>>, "totally-unknown-ext")
    == Error(Nil)
}

pub fn detect_with_extension_strict_prefers_magic_over_extension_test() {
  mimetype.detect_with_extension(
    <<0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A>>,
    "txt",
  )
  |> assert_mime("image/png")
}

pub fn detect_with_extension_strict_falls_back_to_extension_test() {
  mimetype.detect_with_extension(<<1, 2, 3, 4>>, "csv")
  |> assert_mime("text/csv")
}

pub fn detect_with_extension_strict_returns_no_match_when_both_are_unknown_test() {
  assert mimetype.detect_with_extension(<<1, 2, 3, 4>>, "totally-unknown-ext")
    == Error(Nil)
}

pub fn detect_with_extension_normalizes_leading_dot_and_case_test() {
  mimetype.detect_with_extension(<<1, 2, 3, 4>>, ".JSON")
  |> assert_mime("application/json")
}

pub fn detect_with_extension_uses_extension_for_empty_bytes_test() {
  mimetype.detect_with_extension(<<>>, "pdf")
  |> assert_mime("application/pdf")
}

pub fn detect_with_filename_falls_back_when_magic_is_unknown_test() {
  mimetype.detect_with_filename(<<1, 2, 3, 4>>, "report.csv")
  |> assert_mime("text/csv")
}

pub fn detect_with_filename_strict_falls_back_to_filename_test() {
  mimetype.detect_with_filename(<<1, 2, 3, 4>>, "report.csv")
  |> assert_mime("text/csv")
}

pub fn detect_with_filename_strict_returns_no_match_when_both_are_unknown_test() {
  assert mimetype.detect_with_filename(<<1, 2, 3, 4>>, "README") == Error(Nil)
}

pub fn detect_with_filename_prefers_magic_over_extension_test() {
  mimetype.detect_with_filename(
    <<0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A>>,
    "not-really.txt",
  )
  |> assert_mime("image/png")
}

// Regression: issue #58 — printable-ASCII content used to be treated
// as a "matched signature" by `detect_with_filename`, so the filename
// hint was ignored. `text/csv` for `.csv` is the canonical case.
pub fn detect_with_filename_prefers_filename_over_printable_ascii_csv_test() {
  let bytes = <<
    "type,severity,message,occurred_at\nlogin,info,hi,2026-04-28\n":utf8,
  >>
  mimetype.detect_with_filename(bytes, "fixtures.csv")
  |> assert_mime("text/csv")
}

pub fn detect_with_filename_prefers_filename_over_printable_ascii_md_test() {
  mimetype.detect_with_filename(<<"# Title\n\nbody\n":utf8>>, "dump.md")
  |> assert_mime("text/markdown")
}

pub fn detect_with_filename_falls_back_to_text_plain_when_filename_unknown_test() {
  // Plain ASCII + filename without a known extension: the
  // printable-ASCII heuristic is still the right last resort.
  mimetype.detect_with_filename(<<"plain text\n":utf8>>, "README")
  |> assert_mime("text/plain")
}

pub fn detect_with_extension_prefers_extension_over_printable_ascii_csv_test() {
  mimetype.detect_with_extension(<<"a,b,c\n1,2,3\n":utf8>>, "csv")
  |> assert_mime("text/csv")
}

pub fn detect_with_extension_strict_prefers_extension_over_printable_ascii_csv_test() {
  mimetype.detect_with_extension(<<"a,b,c\n1,2,3\n":utf8>>, "csv")
  |> assert_mime("text/csv")
}

// #127: a binary-claiming extension must not override a text-shaped
// byte payload. The extension would be attacker-controlled in an
// upload pipeline; trusting it to call a text payload `image/png`
// lets the upstream (image renderer, validator) process attacker
// text as if it were an image.

pub fn detect_with_extension_text_bytes_with_png_ext_returns_text_test() {
  let txt = <<"hello world this is plain text":utf8>>
  mimetype.detect_with_extension(txt, "png")
  |> assert_mime("text/plain")
}

pub fn detect_with_extension_text_bytes_with_zip_ext_returns_text_test() {
  let txt = <<"another plain text payload":utf8>>
  mimetype.detect_with_extension(txt, "zip")
  |> assert_mime("text/plain")
}

pub fn detect_with_extension_text_bytes_with_jpg_ext_returns_text_test() {
  mimetype.detect_with_extension(<<"hello":utf8>>, "jpg")
  |> assert_mime("text/plain")
}

pub fn detect_with_extension_json_bytes_with_png_ext_returns_json_test() {
  // JSON is detected by structural sniff in `detect_signature_only`,
  // so the extension is never consulted — JSON wins regardless.
  let json = <<"{\"key\": \"value\"}":utf8>>
  mimetype.detect_with_extension(json, "png")
  |> assert_mime("application/json")
}

pub fn detect_with_extension_xml_bytes_with_zip_ext_returns_xml_test() {
  let xml = <<"<?xml version=\"1.0\"?>":utf8>>
  mimetype.detect_with_extension(xml, "zip")
  |> assert_mime("application/xml")
}

pub fn detect_with_extension_text_bytes_with_csv_ext_still_returns_csv_test() {
  // The fix must not regress the text-compatible extension case. A
  // .csv extension is a stronger signal than the printable-ASCII
  // heuristic's "text/plain", so it still wins.
  mimetype.detect_with_extension(<<"plain text payload":utf8>>, "csv")
  |> assert_mime("text/csv")
}

pub fn detect_with_filename_text_bytes_with_png_filename_returns_text_test() {
  // Same rule applies to detect_with_filename.
  mimetype.detect_with_filename(<<"hello plain text":utf8>>, "evil.png")
  |> assert_mime("text/plain")
}

pub fn detect_with_extension_falls_back_to_text_plain_when_extension_unknown_test() {
  mimetype.detect_with_extension(<<"plain text\n":utf8>>, "totally-unknown-ext")
  |> assert_mime("text/plain")
}

pub fn detect_signature_only_returns_ok_for_binary_signature_test() {
  mimetype.detect_signature_only(<<
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  >>)
  |> assert_mime("image/png")
}

pub fn detect_signature_only_returns_ok_for_structural_sniff_test() {
  mimetype.detect_signature_only(<<"{\"x\":1}":utf8>>)
  |> assert_mime("application/json")
}

pub fn detect_signature_only_returns_ok_for_bom_tagged_text_test() {
  // BOM-tagged text is a real signature, not the printable-ASCII
  // heuristic, so it must still be returned.
  mimetype.detect_signature_only(<<0xEF, 0xBB, 0xBF, "hello":utf8>>)
  |> assert_mime("text/plain; charset=utf-8")
}

pub fn detect_signature_only_returns_no_match_for_printable_ascii_test() {
  // The whole point of this helper: plain printable ASCII is *not*
  // a signature match here.
  assert mimetype.detect_signature_only(<<"plain text\n":utf8>>) == Error(Nil)
}

pub fn detect_signature_only_returns_empty_input_for_empty_test() {
  assert mimetype.detect_signature_only(<<>>) == Error(Nil)
}

pub fn detect_signature_only_returns_no_match_for_unknown_binary_test() {
  assert mimetype.detect_signature_only(<<1, 2, 3, 4>>) == Error(Nil)
}

pub fn detect_json_empty_object_test() {
  assert_detects(<<"{}":utf8>>, "application/json")
}

pub fn detect_json_empty_array_test() {
  assert_detects(<<"[]":utf8>>, "application/json")
}

pub fn detect_json_object_with_nested_array_test() {
  assert_detects(<<"{\"a\": 1, \"b\": [true, null]}":utf8>>, "application/json")
}

pub fn detect_json_array_of_numbers_test() {
  assert_detects(<<"[1, 2, 3]":utf8>>, "application/json")
}

pub fn detect_json_array_of_strings_test() {
  assert_detects(<<"[\"a\", \"b\", \"c\"]":utf8>>, "application/json")
}

pub fn detect_json_with_leading_whitespace_test() {
  assert_detects(<<"   \n  {\"a\":1}":utf8>>, "application/json")
}

pub fn detect_json_with_utf8_bom_test() {
  assert_detects(<<0xEF, 0xBB, 0xBF, "{\"a\":1}":utf8>>, "application/json")
}

pub fn detect_json_truncated_object_test() {
  assert_detects(<<"{\"a\": 1":utf8>>, "application/json")
}

pub fn detect_json_truncated_array_test() {
  assert_detects(<<"[1, 2,":utf8>>, "application/json")
}

pub fn detect_json_string_with_escaped_quote_test() {
  assert_detects(<<"{\"k\":\"a\\\"b\"}":utf8>>, "application/json")
}

pub fn detect_json_string_with_escaped_backslash_test() {
  assert_detects(<<"{\"k\":\"a\\\\b\"}":utf8>>, "application/json")
}

pub fn detect_json_negative_number_test() {
  assert_detects(<<"[-1, -2.5, -1e10]":utf8>>, "application/json")
}

pub fn detect_json_nested_object_test() {
  assert_detects(<<"{\"a\":{\"b\":{\"c\":1}}}":utf8>>, "application/json")
}

pub fn detect_json_rejects_unquoted_words_test() {
  // JSON detector correctly rejects; falls through to text/plain (ASCII).
  assert_detects(<<"{ this is not json }":utf8>>, "text/plain")
}

pub fn detect_json_rejects_plain_text_test() {
  assert_detects(<<"Hello world":utf8>>, "text/plain")
}

pub fn detect_json_html_input_matches_html_test() {
  assert_detects(<<"<html>":utf8>>, "text/html")
}

pub fn detect_json_rejects_bare_number_test() {
  assert_detects(<<"42":utf8>>, "text/plain")
}

pub fn detect_json_rejects_bare_string_test() {
  assert_detects(<<"\"foo\"":utf8>>, "text/plain")
}

pub fn detect_json_rejects_bare_true_test() {
  assert_detects(<<"true":utf8>>, "text/plain")
}

pub fn detect_json_rejects_bom_only_test() {
  // After #20, a lone UTF-8 BOM is classified as text/plain; charset=utf-8.
  assert_detects(<<0xEF, 0xBB, 0xBF>>, "text/plain; charset=utf-8")
}

pub fn detect_json_rejects_open_brace_with_garbage_test() {
  assert_detects(<<"{abc":utf8>>, "text/plain")
}

pub fn detect_json_rejects_object_with_unquoted_key_test() {
  assert_detects(<<"{key: 1}":utf8>>, "text/plain")
}

pub fn detect_json_rejects_object_missing_colon_test() {
  assert_detects(<<"{\"key\" 1}":utf8>>, "text/plain")
}

pub fn detect_json_rejects_trailing_comma_in_object_test() {
  assert_detects(<<"{\"a\":1,}":utf8>>, "text/plain")
}

pub fn detect_json_rejects_trailing_comma_in_array_test() {
  assert_detects(<<"[1,2,]":utf8>>, "text/plain")
}

pub fn detect_json_strict_returns_ok_test() {
  mimetype.detect(<<"{\"x\":1}":utf8>>)
  |> assert_mime("application/json")
}

pub fn detect_json_array_of_objects_test() {
  assert_detects(<<"[{\"a\":1},{\"b\":2}]":utf8>>, "application/json")
}

pub fn detect_json_object_with_multibyte_utf8_value_test() {
  assert_detects(<<"{\"name\":\"日本語\"}":utf8>>, "application/json")
}

pub fn detect_json_rejects_whitespace_only_test() {
  assert_detects(<<" \n\t\r ":utf8>>, "text/plain")
}

pub fn detect_json_truncated_after_whitespace_test() {
  assert_detects(<<"{\"a\":   ":utf8>>, "application/json")
}

pub fn detect_html_doctype_test() {
  assert_detects(
    <<"<!DOCTYPE html><html><body></body></html>":utf8>>,
    "text/html",
  )
}

pub fn detect_html_doctype_lowercase_test() {
  assert_detects(<<"<!doctype html>":utf8>>, "text/html")
}

pub fn detect_html_uppercase_tag_test() {
  assert_detects(<<"<HTML>":utf8>>, "text/html")
}

pub fn detect_html_with_leading_whitespace_test() {
  assert_detects(<<"   \n\t<html>":utf8>>, "text/html")
}

pub fn detect_html_with_utf8_bom_test() {
  assert_detects(<<0xEF, 0xBB, 0xBF, "<html>":utf8>>, "text/html")
}

pub fn detect_html_head_test() {
  assert_detects(<<"<head>":utf8>>, "text/html")
}

pub fn detect_html_body_test() {
  assert_detects(<<"<body>":utf8>>, "text/html")
}

pub fn detect_html_script_test() {
  assert_detects(<<"<script>":utf8>>, "text/html")
}

pub fn detect_html_div_test() {
  assert_detects(<<"<div class=\"x\">":utf8>>, "text/html")
}

pub fn detect_html_short_tag_a_test() {
  assert_detects(<<"<a href=\"/\">":utf8>>, "text/html")
}

pub fn detect_html_short_tag_p_test() {
  assert_detects(<<"<p>hello":utf8>>, "text/html")
}

pub fn detect_html_tag_needs_a_terminating_byte_test() {
  assert_detects(<<"<html":utf8>>, "text/plain")
  assert_detects(<<"<html ":utf8>>, "text/html")
}

pub fn detect_html_rejects_unknown_tag_test() {
  assert_detects(<<"<not-a-known-tag>":utf8>>, "text/plain")
}

pub fn detect_html_rejects_space_after_lt_test() {
  assert_detects(<<"< html>":utf8>>, "text/plain")
}

pub fn detect_html_rejects_address_via_short_a_signature_test() {
  assert_detects(<<"<address>":utf8>>, "text/plain")
}

pub fn detect_html_rejects_pre_via_short_p_signature_test() {
  assert_detects(<<"<pre>":utf8>>, "text/plain")
}

pub fn detect_html_rejects_plain_text_test() {
  assert_detects(<<"Hello world":utf8>>, "text/plain")
}

pub fn detect_xml_declaration_test() {
  assert_detects(<<"<?xml version=\"1.0\"?><root/>":utf8>>, "application/xml")
}

pub fn detect_xml_with_encoding_test() {
  assert_detects(
    <<"<?xml version=\"1.0\" encoding=\"UTF-8\"?>":utf8>>,
    "application/xml",
  )
}

pub fn detect_xml_with_leading_whitespace_test() {
  assert_detects(<<"  \n<?xml ?>":utf8>>, "application/xml")
}

pub fn detect_xml_with_utf8_bom_test() {
  assert_detects(
    <<0xEF, 0xBB, 0xBF, "<?xml version=\"1.0\"?>":utf8>>,
    "application/xml",
  )
}

pub fn detect_xml_truncated_test() {
  assert_detects(<<"<?xml ":utf8>>, "application/xml")
}

pub fn detect_xml_rejects_uppercase_declaration_test() {
  assert_detects(<<"<?XML version=\"1.0\"?>":utf8>>, "text/plain")
}

pub fn detect_xml_rejects_processing_instruction_other_than_xml_test() {
  assert_detects(<<"<?php ?>":utf8>>, "text/plain")
}

pub fn detect_xml_strict_returns_ok_test() {
  mimetype.detect(<<"<?xml version=\"1.0\"?>":utf8>>)
  |> assert_mime("application/xml")
}

pub fn detect_html_strict_returns_ok_test() {
  mimetype.detect(<<"<!DOCTYPE html>":utf8>>)
  |> assert_mime("text/html")
}

pub fn detect_svg_root_with_xmlns_test() {
  assert_detects(
    <<
      "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"/>":utf8,
    >>,
    "image/svg+xml",
  )
}

pub fn detect_svg_self_closing_test() {
  assert_detects(<<"<svg/>":utf8>>, "image/svg+xml")
}

pub fn detect_svg_after_xml_prolog_test() {
  assert_detects(<<"<?xml version=\"1.0\"?><svg></svg>":utf8>>, "image/svg+xml")
}

pub fn detect_svg_after_xml_prolog_and_doctype_test() {
  assert_detects(
    <<
      "<?xml version=\"1.0\"?>\n<!DOCTYPE svg PUBLIC \"-//W3C//DTD SVG 1.1//EN\" \"http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd\">\n<svg>":utf8,
    >>,
    "image/svg+xml",
  )
}

pub fn detect_svg_after_comment_test() {
  assert_detects(
    <<"<?xml version=\"1.0\"?><!-- some comment --><svg/>":utf8>>,
    "image/svg+xml",
  )
}

pub fn detect_svg_with_utf8_bom_test() {
  assert_detects(<<0xEF, 0xBB, 0xBF, "<svg/>":utf8>>, "image/svg+xml")
}

pub fn detect_svg_with_leading_whitespace_test() {
  assert_detects(<<"   \n  <svg></svg>":utf8>>, "image/svg+xml")
}

pub fn detect_svg_root_needs_a_terminating_byte_test() {
  assert_detects(<<"<svg":utf8>>, "text/plain")
  assert_detects(<<"<svg/":utf8>>, "image/svg+xml")
}

pub fn detect_svg_rejects_uppercase_root_test() {
  // <SVG> is not SVG (XML element names are case-sensitive). After #20 it
  // falls through to text/plain instead of octet-stream.
  assert_detects(<<"<SVG>":utf8>>, "text/plain")
}

pub fn detect_svg_rejects_extended_name_test() {
  // <svg-fake> must not match: after <svg, the next byte (-) is not a
  // tag terminator. Falls through to text/plain.
  assert_detects(<<"<svg-fake>":utf8>>, "text/plain")
}

pub fn detect_svg_xml_prolog_without_svg_falls_back_to_xml_test() {
  assert_detects(<<"<?xml ?><html>":utf8>>, "application/xml")
}

pub fn detect_svg_strict_returns_ok_test() {
  mimetype.detect(<<"<svg/>":utf8>>)
  |> assert_mime("image/svg+xml")
}

pub fn detect_ttf_test() {
  assert_detects(<<0x00, 0x01, 0x00, 0x00>>, "font/ttf")
}

pub fn detect_otf_test() {
  assert_detects(<<"OTTO":utf8>>, "font/otf")
}

pub fn detect_ttc_test() {
  assert_detects(<<"ttcf":utf8>>, "font/collection")
}

pub fn detect_woff_test() {
  assert_detects(<<"wOFF":utf8>>, "font/woff")
}

pub fn detect_woff2_test() {
  assert_detects(<<"wOF2":utf8>>, "font/woff2")
}

pub fn detect_eot_test() {
  // EOT signature: "LP" at offset 8, "00 00 01" at offset 34.
  let bytes = <<
    0:size({ 8 * 8 }),
    "LP":utf8,
    0:size({ 24 * 8 }),
    0x00,
    0x00,
    0x01,
  >>
  assert_detects(bytes, "application/vnd.ms-fontobject")
}

pub fn detect_eot_strict_returns_ok_test() {
  let bytes = <<
    0:size({ 8 * 8 }),
    "LP":utf8,
    0:size({ 24 * 8 }),
    0x00,
    0x00,
    0x01,
  >>
  mimetype.detect(bytes)
  |> assert_mime("application/vnd.ms-fontobject")
}

pub fn detect_eot_rejects_missing_offset_34_magic_test() {
  // "LP" at offset 8 alone is not enough — must also have 00 00 01 at 34.
  let bytes = <<0:size({ 8 * 8 }), "LP":utf8, 0:size({ 27 * 8 })>>
  assert_no_match(bytes)
}

pub fn detect_font_strict_returns_ok_for_ttf_test() {
  mimetype.detect(<<0x00, 0x01, 0x00, 0x00>>)
  |> assert_mime("font/ttf")
}

pub fn detect_psd_test() {
  assert_detects(<<0x38, 0x42, 0x50, 0x53>>, "image/vnd.adobe.photoshop")
}

pub fn detect_jp2_test() {
  assert_detects(
    <<0x00, 0x00, 0x00, 0x0C, 0x6A, 0x50, 0x20, 0x20, 0x0D, 0x0A, 0x87, 0x0A>>,
    "image/jp2",
  )
}

pub fn detect_jxl_container_test() {
  assert_detects(
    <<0x00, 0x00, 0x00, 0x0C, 0x4A, 0x58, 0x4C, 0x20, 0x0D, 0x0A, 0x87, 0x0A>>,
    "image/jxl",
  )
}

pub fn detect_jxl_codestream_test() {
  assert_detects(<<0xFF, 0x0A>>, "image/jxl")
}

pub fn detect_dds_test() {
  assert_detects(<<"DDS ":utf8>>, "image/vnd.ms-dds")
}

pub fn detect_hdr_radiance_test() {
  assert_detects(
    <<"#?RADIANCE":utf8, 0x0A, "GAMMA=1.0":utf8>>,
    "image/vnd.radiance",
  )
}

pub fn detect_exr_test() {
  assert_detects(<<0x76, 0x2F, 0x31, 0x01>>, "image/x-exr")
}

pub fn detect_qoi_test() {
  assert_detects(<<"qoif":utf8, 0, 0, 0, 0>>, "image/x-qoi")
}

pub fn detect_fits_test() {
  assert_detects(<<"SIMPLE  = ":utf8, "T":utf8>>, "image/fits")
}

pub fn detect_image_strict_returns_ok_for_psd_test() {
  mimetype.detect(<<0x38, 0x42, 0x50, 0x53>>)
  |> assert_mime("image/vnd.adobe.photoshop")
}

pub fn detect_lz4_frame_test() {
  assert_detects(<<0x04, 0x22, 0x4D, 0x18>>, "application/x-lz4")
}

pub fn detect_lz4_legacy_test() {
  assert_detects(<<0x02, 0x21, 0x4C, 0x18>>, "application/x-lz4")
}

pub fn detect_lzip_test() {
  assert_detects(<<"LZIP":utf8>>, "application/x-lzip")
}

pub fn detect_snappy_framed_test() {
  assert_detects(
    <<0xFF, 0x06, 0x00, 0x00, 0x73, 0x4E, 0x61, 0x50, 0x70, 0x59>>,
    "application/x-snappy-framed",
  )
}

pub fn detect_compress_test() {
  assert_detects(<<0x1F, 0x9D>>, "application/x-compress")
}

pub fn detect_ar_archive_test() {
  assert_detects(<<"!<arch>":utf8, 0x0A>>, "application/x-archive")
}

pub fn detect_lzh_method_5_test() {
  // 2 bytes size, `-lh5-`, method byte 5, trailing `-`.
  assert_detects(<<0, 0, "-lh5-":utf8>>, "application/x-lzh-compressed")
}

pub fn detect_lzh_method_0_test() {
  assert_detects(<<0, 0, "-lh0-":utf8>>, "application/x-lzh-compressed")
}

pub fn detect_zlib_default_compression_test() {
  // 0x78 0x9C is the most common zlib stream prefix (default compression).
  assert_detects(<<0x78, 0x9C, 0x00, 0x00>>, "application/zlib")
}

pub fn detect_zlib_best_compression_test() {
  assert_detects(<<0x78, 0xDA, 0x00, 0x00>>, "application/zlib")
}

pub fn detect_zlib_does_not_steal_png_test() {
  // PNG bytes start with 0x89 PNG... — must NOT be detected as zlib even
  // though PNG contains zlib internally. Verifies signature ordering.
  assert_detects(
    <<0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A>>,
    "image/png",
  )
}

pub fn detect_compression_strict_returns_ok_for_lzip_test() {
  mimetype.detect(<<"LZIP":utf8>>)
  |> assert_mime("application/x-lzip")
}

pub fn detect_aac_adts_test() {
  // ADTS sync: 0xFF then 0xF0/F1/F8/F9.
  assert_detects(<<0xFF, 0xF1, 0x00, 0x00>>, "audio/aac")
}

pub fn detect_aac_adif_test() {
  assert_detects(<<"ADIF":utf8>>, "audio/aac")
}

pub fn detect_amr_test() {
  assert_detects(<<"#!AMR":utf8, 0x0A, 0x00, 0x00>>, "audio/amr")
}

pub fn detect_amr_wb_test() {
  assert_detects(<<"#!AMR-WB":utf8, 0x0A, 0x00, 0x00>>, "audio/amr-wb")
}

pub fn detect_ac3_test() {
  assert_detects(<<0x0B, 0x77, 0x00, 0x00>>, "audio/ac3")
}

pub fn detect_asf_test() {
  assert_detects(
    <<
      0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11, 0xA6, 0xD9, 0x00, 0xAA,
      0x00, 0x62, 0xCE, 0x6C,
    >>,
    "application/vnd.ms-asf",
  )
}

pub fn detect_flv_test() {
  assert_detects(<<"FLV":utf8, 0x01, 0x05>>, "video/x-flv")
}

pub fn detect_matroska_test() {
  // EBML magic + DocType element (0x4282) + length 0x88 + "matroska".
  let bytes = <<
    0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42, 0x86, 0x81, 0x01, 0x42, 0xF7, 0x81, 0x01,
    0x42, 0x82, 0x88, "matroska":utf8,
  >>
  assert_detects(bytes, "video/matroska")
}

pub fn detect_webm_test() {
  // EBML magic + DocType element (0x4282) + length 0x84 + "webm".
  let bytes = <<
    0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42, 0x86, 0x81, 0x01, 0x42, 0xF7, 0x81, 0x01,
    0x42, 0x82, 0x84, "webm":utf8,
  >>
  assert_detects(bytes, "video/webm")
}

pub fn detect_ebml_without_doctype_falls_back_test() {
  // EBML magic alone (no matroska/webm DocType in budget) → falls back.
  assert_no_match(<<0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42, 0x86, 0x81, 0x01>>)
}

pub fn detect_av_strict_returns_ok_for_amr_test() {
  mimetype.detect(<<"#!AMR":utf8, 0x0A>>)
  |> assert_mime("audio/amr")
}

pub fn detect_text_plain_utf8_bom_test() {
  assert_detects(
    <<0xEF, 0xBB, 0xBF, "Hello world":utf8>>,
    "text/plain; charset=utf-8",
  )
}

pub fn detect_text_plain_utf16le_bom_test() {
  assert_detects(
    <<0xFF, 0xFE, "H":utf8, 0x00, "i":utf8, 0x00>>,
    "text/plain; charset=utf-16le",
  )
}

pub fn detect_text_plain_utf16be_bom_test() {
  assert_detects(
    <<0xFE, 0xFF, 0x00, "H":utf8, 0x00, "i":utf8>>,
    "text/plain; charset=utf-16be",
  )
}

pub fn detect_text_plain_utf32le_bom_test() {
  assert_detects(
    <<0xFF, 0xFE, 0x00, 0x00, "H":utf8, 0x00, 0x00, 0x00>>,
    "text/plain; charset=utf-32le",
  )
}

pub fn detect_text_plain_utf32be_bom_test() {
  assert_detects(
    <<0x00, 0x00, 0xFE, 0xFF, 0x00, 0x00, 0x00, "H":utf8>>,
    "text/plain; charset=utf-32be",
  )
}

pub fn detect_text_plain_ascii_only_test() {
  assert_detects(<<"Hello world\n":utf8>>, "text/plain")
}

pub fn detect_text_plain_config_style_test() {
  assert_detects(<<"key=value\n# comment\n":utf8>>, "text/plain")
}

pub fn detect_text_plain_with_tabs_and_crlf_test() {
  assert_detects(<<"a\tb\r\nc\td\r\n":utf8>>, "text/plain")
}

pub fn detect_text_plain_rejects_binary_with_nul_test() {
  assert_no_match(<<0x00, 0x01, 0x02, 0x03>>)
}

pub fn detect_text_plain_accepts_high_bytes_test() {
  // WHATWG MIME Sniffing does not count bytes at or above 0x80 as binary.
  assert_detects(<<"hello":utf8, 0xC3>>, "text/plain")
}

pub fn detect_text_plain_rejects_empty_test() {
  // Empty stays at default; the text/plain heuristic must not catch empty.
  assert_no_match(<<>>)
}

pub fn detect_text_plain_does_not_steal_png_test() {
  // PNG bytes start with 0x89 (binary) so the text heuristic must not fire.
  assert_detects(
    <<0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A>>,
    "image/png",
  )
}

pub fn detect_text_plain_does_not_steal_json_test() {
  // JSON content classified as application/json, not text/plain, even though
  // it's all printable ASCII. Verifies signature ordering (JSON before text).
  assert_detects(<<"{\"x\":1}":utf8>>, "application/json")
}

pub fn detect_text_plain_strict_returns_ok_test() {
  mimetype.detect(<<"plain text":utf8>>)
  |> assert_mime("text/plain")
}

pub fn is_a_reflexive_test() {
  assert mimetype.is_a(mt("application/zip"), mt("application/zip"))
}

pub fn is_a_docx_inherits_from_zip_test() {
  assert mimetype.is_a(
    mt(
      "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    ),
    mt("application/zip"),
  )
}

pub fn is_a_svg_inherits_from_xml_test() {
  assert mimetype.is_a(mt("image/svg+xml"), mt("application/xml"))
  assert !mimetype.is_a(mt("image/svg+xml"), mt("text/xml"))
}

pub fn is_a_unrelated_returns_false_test() {
  assert !mimetype.is_a(mt("image/png"), mt("application/zip"))
}

pub fn is_a_normalizes_essence_test() {
  // Parameters and case differences are stripped before comparison.
  assert mimetype.is_a(
    mt("APPLICATION/ZIP; charset=utf-8"),
    mt("application/zip"),
  )
}

pub fn is_zip_based_apk_test() {
  assert is_zip(mt("application/vnd.android.package-archive")) == True
}

pub fn is_zip_based_jar_test() {
  assert is_zip(mt("application/java-archive"))
}

pub fn is_zip_based_epub_test() {
  assert is_zip(mt("application/epub+zip"))
}

pub fn is_zip_based_zip_itself_test() {
  assert is_zip(mt("application/zip"))
}

pub fn is_zip_based_png_test() {
  assert !is_zip(mt("image/png"))
}

pub fn is_xml_based_svg_test() {
  assert is_xml(mt("image/svg+xml"))
}

pub fn is_xml_based_text_xml_test() {
  assert is_xml(mt("text/xml"))
}

pub fn is_xml_based_application_xml_test() {
  assert is_xml(mt("application/xml"))
}

pub fn is_xml_based_html_test() {
  // HTML is sniffable but is not XML; it is not a child of text/xml.
  assert !is_xml(mt("text/html"))
}

// #128 / #130: every `*+xml` type is XML-based per RFC 6839 §3.1.

pub fn is_xml_based_xhtml_plus_xml_test() {
  assert is_xml(mt("application/xhtml+xml"))
}

pub fn is_xml_based_atom_plus_xml_test() {
  assert is_xml(mt("application/atom+xml"))
}

pub fn is_xml_based_rss_plus_xml_test() {
  assert is_xml(mt("application/rss+xml"))
}

pub fn is_xml_based_soap_plus_xml_test() {
  assert is_xml(mt("application/soap+xml"))
}

pub fn is_xml_based_arbitrary_plus_xml_test() {
  // Any unknown `*+xml` registration is still XML-based per the
  // suffix grammar, not just the well-known ones.
  assert is_xml(mt("application/foo+xml"))
}

pub fn is_a_xhtml_is_application_xml_test() {
  assert mimetype.is_a(mt("application/xhtml+xml"), mt("application/xml"))
}

pub fn is_a_atom_is_application_xml_test() {
  assert mimetype.is_a(mt("application/atom+xml"), mt("application/xml"))
}

pub fn is_a_ld_json_is_application_json_test() {
  assert mimetype.is_a(mt("application/ld+json"), mt("application/json"))
}

pub fn is_a_hal_json_is_application_json_test() {
  assert mimetype.is_a(mt("application/hal+json"), mt("application/json"))
}

pub fn is_a_unknown_plus_zip_is_application_zip_test() {
  // `+zip` is one of the four RFC 6839 suffixes — an unregistered
  // `application/x-custom+zip` is still a ZIP container.
  assert mimetype.is_a(mt("application/x-custom+zip"), mt("application/zip"))
}

pub fn is_a_unknown_plus_cbor_is_application_cbor_test() {
  assert mimetype.is_a(mt("application/x-custom+cbor"), mt("application/cbor"))
}

pub fn is_a_suffix_does_not_cross_to_other_parent_test() {
  // `+json` does not imply `application/xml`, etc.
  assert !mimetype.is_a(mt("application/ld+json"), mt("application/xml"))
}

pub fn ancestors_xhtml_plus_xml_test() {
  assert mimetype.ancestors(mt("application/xhtml+xml"))
    |> list.map(mimetype.to_string)
    == ["application/xml"]
}

pub fn ancestors_ld_plus_json_test() {
  assert mimetype.ancestors(mt("application/ld+json"))
    |> list.map(mimetype.to_string)
    == ["application/json"]
}

pub fn ancestors_epub_test() {
  assert mimetype.ancestors(mt("application/epub+zip"))
    |> list.map(mimetype.to_string)
    == ["application/zip"]
}

pub fn ancestors_root_returns_empty_test() {
  assert mimetype.ancestors(mt("application/octet-stream")) == []
}

pub fn ancestors_unknown_mime_returns_empty_test() {
  assert mimetype.ancestors(mt("application/x-not-real")) == []
}

pub fn ancestors_msword_inherits_from_ole_test() {
  assert mimetype.ancestors(mt("application/msword"))
    |> list.map(mimetype.to_string)
    == ["application/x-ole-storage"]
}

pub fn detect_charset_html_meta_charset_test() {
  assert mimetype.detect_charset(<<
      "<html><head><meta charset=\"utf-8\"></head></html>":utf8,
    >>)
    == Ok("utf-8")
}

pub fn detect_charset_html_meta_charset_uppercase_test() {
  assert mimetype.detect_charset(<<
      "<html><head><meta charset=\"Shift_JIS\"></head></html>":utf8,
    >>)
    == Ok("shift_jis")
}

pub fn detect_charset_html_http_equiv_content_charset_test() {
  assert mimetype.detect_charset(<<
      "<html><head><meta http-equiv=\"Content-Type\" content=\"text/html; charset=Shift_JIS\"></head></html>":utf8,
    >>)
    == Ok("shift_jis")
}

pub fn detect_charset_xml_encoding_test() {
  assert mimetype.detect_charset(<<
      "<?xml version=\"1.0\" encoding=\"UTF-8\"?><root/>":utf8,
    >>)
    == Ok("utf-8")
}

pub fn detect_charset_utf8_bom_wins_over_meta_test() {
  assert mimetype.detect_charset(<<
      0xEF, 0xBB, 0xBF, "<html><meta charset=\"latin1\"></html>":utf8,
    >>)
    == Ok("utf-8")
}

pub fn detect_charset_pure_ascii_test() {
  assert mimetype.detect_charset(<<"Hello world\n":utf8>>) == Ok("us-ascii")
}

pub fn detect_charset_valid_utf8_multibyte_test() {
  assert mimetype.detect_charset(<<"こんにちは":utf8>>) == Ok("utf-8")
}

pub fn detect_charset_html_with_utf8_body_no_meta_test() {
  assert mimetype.detect_charset(<<"<html><body>こんにちは</body></html>":utf8>>)
    == Ok("utf-8")
}

pub fn detect_charset_invalid_utf8_returns_no_match_test() {
  // 0xC0 0x20 — invalid UTF-8 (0xC0 is an over-long encoding lead byte that
  // cannot be followed by 0x20 in valid UTF-8).
  assert mimetype.detect_charset(<<0x48, 0x69, 0xC0, 0x20>>) == Error(Nil)
}

pub fn detect_charset_rejects_ill_formed_3_and_4_byte_sequences_test() {
  // Unicode Table 3-7: overlong forms, UTF-16 surrogates and code points
  // above U+10FFFF are not UTF-8 even though every byte is in the
  // lead / continuation range.
  [
    <<0xE0, 0x80, 0x80>>,
    <<0xE0, 0x9F, 0xBF>>,
    <<0xED, 0xA0, 0x80>>,
    <<0xED, 0xBF, 0xBF>>,
    <<0xF0, 0x80, 0x80, 0x80>>,
    <<0xF0, 0x8F, 0xBF, 0xBF>>,
    <<0xF4, 0x90, 0x80, 0x80>>,
    <<0xF4, 0xBF, 0xBF, 0xBF>>,
  ]
  |> list.each(fn(sequence) {
    assert mimetype.detect_charset(<<"x":utf8, sequence:bits>>) == Error(Nil)
  })
  // The first and last code points of each narrowed range stay valid.
  [
    <<0xE0, 0xA0, 0x80>>,
    <<0xED, 0x9F, 0xBF>>,
    <<0xEE, 0x80, 0x80>>,
    <<0xF0, 0x90, 0x80, 0x80>>,
    <<0xF4, 0x8F, 0xBF, 0xBF>>,
  ]
  |> list.each(fn(sequence) {
    assert mimetype.detect_charset(<<"x":utf8, sequence:bits>>) == Ok("utf-8")
  })
}

pub fn detect_charset_empty_returns_empty_input_test() {
  assert mimetype.detect_charset(<<>>) == Error(Nil)
}

pub fn detect_charset_truncated_meta_does_not_false_positive_test() {
  // <meta charset="u — incomplete attribute, no closing quote. The
  // quoted-value reader can't find the closing quote, but all-ASCII
  // input still falls through to us-ascii via the UTF-8 fallback.
  assert mimetype.detect_charset(<<"<meta charset=\"u":utf8>>) == Ok("us-ascii")
}

pub fn detect_charset_utf16_le_bom_test() {
  assert mimetype.detect_charset(<<0xFF, 0xFE, 0x48, 0x00, 0x69, 0x00>>)
    == Ok("utf-16le")
}

pub fn detect_charset_utf16_be_bom_test() {
  assert mimetype.detect_charset(<<0xFE, 0xFF, 0x00, 0x48, 0x00, 0x69>>)
    == Ok("utf-16be")
}

pub fn detect_charset_utf32_le_bom_test() {
  assert mimetype.detect_charset(<<
      0xFF,
      0xFE,
      0x00,
      0x00,
      0x48,
      0x00,
      0x00,
      0x00,
    >>)
    == Ok("utf-32le")
}

pub fn detect_charset_utf32_be_bom_test() {
  assert mimetype.detect_charset(<<
      0x00,
      0x00,
      0xFE,
      0xFF,
      0x00,
      0x00,
      0x00,
      0x48,
    >>)
    == Ok("utf-32be")
}

// ---------------------------------------------------------------------------
// Issue #73: expanded cross-target corpus for detect_reader and
// filename-aware detection. These tests run on both Erlang and JavaScript
// because the test file has no @target gates, so they assert behavior
// parity across targets in addition to the explicit precedence rules.
// ---------------------------------------------------------------------------

// detect_reader parity: the reader-based path must yield the same MimeType
// as the BitArray-based path for diverse signature kinds (binary magic,
// ZIP-container allowlist, structural sniffs).

// detect_reader_strict: edge cases for empty / partial reader payloads.

// ZIP-container allowlist negative cases: malformed allowlist hints must
// fall back to application/zip rather than be coerced into a richer type.

pub fn detect_zip_with_wrong_mimetype_entry_falls_back_to_zip_test() {
  // The "mimetype" stored entry exists but its content is not on the
  // allowlist (EPUB, ODT, ODS, ODP). Detection must walk past the entry
  // and report the ZIP base type rather than guess.
  let zip = stored_mimetype_zip_archive(<<"application/x-not-real":utf8>>)
  assert_detects(zip, "application/zip")
}

pub fn detect_zip_with_only_content_types_xml_falls_back_to_zip_test() {
  // OOXML detection requires both [Content_Types].xml and one of the
  // family directories (word/, xl/, ppt/). A ZIP that has the manifest
  // but no family entry must report application/zip.
  let zip =
    bit_array.concat([
      <<0x50, 0x4B, 0x03, 0x04>>,
      <<0x14, 0x00, 0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x00, 0x00, 0x00, 0x00>>,
      <<0x13, 0x00>>,
      <<0x00, 0x00>>,
      <<"[Content_Types].xml":utf8>>,
    ])
  assert_detects(zip, "application/zip")
}

// detect_with_filename / detect_with_extension: edge cases around empty
// inputs and path-form filenames that the lower-level filename parser
// already handles. These assertions pin the helper-level contract so the
// docs can cite precedence with confidence.

pub fn detect_with_filename_uses_filename_for_empty_bytes_test() {
  mimetype.detect_with_filename(<<>>, "report.pdf")
  |> assert_mime("application/pdf")
}

pub fn detect_with_filename_strict_returns_empty_input_for_empty_bytes_and_unknown_filename_test() {
  assert mimetype.detect_with_filename(<<>>, "README") == Error(Nil)
}

pub fn detect_with_extension_strict_returns_empty_input_for_empty_bytes_and_unknown_extension_test() {
  assert mimetype.detect_with_extension(<<>>, "totally-unknown-ext")
    == Error(Nil)
}

pub fn detect_with_filename_handles_path_components_test() {
  // Mirrors filename_to_mime_type's basename extraction: the helper must
  // see only the trailing segment, so directory components don't poison
  // the extension lookup.
  mimetype.detect_with_filename(<<>>, "/tmp/files/note.pdf")
  |> assert_mime("application/pdf")
}

// Issue #143: parse_strict rejects the RFC 7231 §3.1.1.1 parameter-list
// violations that lenient `parse` silently drops — a trailing `;` with no
// parameter, a parameter missing its `=value`, and an empty parameter name.
// `parse` stays lenient by design (real HTTP Content-Type headers carry
// stray semicolons); these tests pin both halves so neither contract drifts.

pub fn parse_strict_rejects_trailing_semicolon_test() {
  let assert Error(mimetype.MalformedParameter(_)) =
    mimetype.parse_strict("text/plain; ")
}

pub fn parse_strict_rejects_bare_semicolon_test() {
  let assert Error(mimetype.MalformedParameter(_)) =
    mimetype.parse_strict("text/plain;")
}

pub fn parse_strict_rejects_consecutive_semicolons_test() {
  let assert Error(mimetype.MalformedParameter(_)) =
    mimetype.parse_strict("text/plain; charset=utf-8;;")
}

pub fn parse_strict_rejects_missing_equals_test() {
  let assert Error(mimetype.MalformedParameter(_)) =
    mimetype.parse_strict("text/plain; key")
}

pub fn parse_strict_rejects_empty_parameter_name_test() {
  let assert Error(mimetype.MalformedParameter(_)) =
    mimetype.parse_strict("text/plain;=value")
}

pub fn parse_strict_accepts_well_formed_parameters_test() {
  assert mimetype.parse_strict("text/plain; charset=utf-8")
    |> result.map(mimetype.to_string)
    == Ok("text/plain; charset=utf-8")
}

pub fn parse_strict_accepts_no_parameters_test() {
  assert mimetype.parse_strict("text/plain")
    |> result.map(mimetype.to_string)
    == Ok("text/plain")
}

// parse_strict still surfaces the existing strict checks.
pub fn parse_strict_still_rejects_non_token_name_test() {
  let assert Error(mimetype.InvalidParameterName(_)) =
    mimetype.parse_strict("text/plain; chars et=utf-8")
}

// Lenient parse keeps dropping the malformed segments (documented contract).
pub fn parse_lenient_drops_malformed_parameters_test() {
  assert mimetype.parse("text/plain; ")
    |> result.map(mimetype.to_string)
    == Ok("text/plain")
  assert mimetype.parse("text/plain; key")
    |> result.map(mimetype.to_string)
    == Ok("text/plain")
  assert mimetype.parse("text/plain;=value")
    |> result.map(mimetype.to_string)
    == Ok("text/plain")
}

fn is_zip(mime: mimetype.MimeType) -> Bool {
  mimetype.is_a(mime, mt("application/zip"))
}

fn is_xml(mime: mimetype.MimeType) -> Bool {
  mimetype.is_a(mime, mt("application/xml"))
}

// The first 32 bytes of real files, the size a caller that only reads a
// file's head passes. The result is the bare essence, without parameters.
pub fn detect_first_32_bytes_of_png_test() {
  let head = <<
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49,
    0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x10, 0x08, 0x06,
    0x00, 0x00, 0x00, 0x1F, 0xF3, 0xFF,
  >>
  assert mimetype.detect(head) |> result.map(mimetype.to_string)
    == Ok("image/png")
}

pub fn detect_first_32_bytes_of_jpeg_test() {
  let head = <<
    0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01,
    0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0xFF, 0xDB, 0x00, 0x43, 0x00, 0x08,
    0x06, 0x06, 0x07, 0x06, 0x05, 0x08,
  >>
  assert mimetype.detect(head) |> result.map(mimetype.to_string)
    == Ok("image/jpeg")
}

pub fn detect_first_32_bytes_of_webp_test() {
  let head = <<
    "RIFF":utf8, 0x24, 0x00, 0x00, 0x00, "WEBP":utf8, "VP8 ":utf8, 0x18, 0x00,
    0x00, 0x00, 0x30, 0x01, 0x00, 0x9D, 0x01, 0x2A, 0x10, 0x00, 0x10, 0x00, 0x00,
    0x47,
  >>
  assert bit_array.byte_size(head) == 32
  assert mimetype.detect(head) |> result.map(mimetype.to_string)
    == Ok("image/webp")
}

pub fn detect_empty_bytes_is_an_error_test() {
  assert mimetype.detect(<<>>) == Error(Nil)
}

pub fn detect_with_filename_empty_bytes_uses_a_known_extension_test() {
  assert mimetype.detect_with_filename(<<>>, "photo.png")
    |> result.map(mimetype.to_string)
    == Ok("image/png")
  assert mimetype.detect_with_filename(<<>>, "notes.txt")
    |> result.map(mimetype.essence)
    == Ok("text/plain")
}

pub fn detect_with_filename_empty_bytes_without_a_known_extension_is_an_error_test() {
  assert mimetype.detect_with_filename(<<>>, "README") == Error(Nil)
  assert mimetype.detect_with_filename(<<>>, "archive.unknown-ext")
    == Error(Nil)
}

pub fn gemini_extensions_map_to_text_gemini_test() {
  assert mimetype.extension_to_mime_type("gmi")
    |> result.map(mimetype.to_string)
    == Ok("text/gemini")
  assert mimetype.filename_to_mime_type("index.gemini")
    |> result.map(mimetype.to_string)
    == Ok("text/gemini")
  assert mimetype.mime_type_to_extensions(mt("text/gemini"))
    == ["gmi", "gemini"]
}

pub fn detect_with_filename_reads_a_gemtext_file_as_text_gemini_test() {
  let page = <<"# Capsule\n\n=> gemini://example.org/ Home\n":utf8>>
  assert mimetype.detect_with_filename(page, "index.gmi")
    |> result.map(mimetype.essence)
    == Ok("text/gemini")
  assert mimetype.is_text(mt("text/gemini"))
}
