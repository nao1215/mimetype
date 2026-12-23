//// Large and hostile inputs. On the JavaScript target only a direct tail
//// call becomes a loop, so a recursion of any other shape overflows the
//// call stack on an input of a few thousand bytes. The expected values
//// are the same on both targets.

import gleam/bit_array
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import mimetype
import mimetype/accept

// Every overflow this file guards against started below 4,000 bytes.
const size = 100_000

const ole_header = <<0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1>>

// Runs `callback` with a fifth of the JavaScript call stack left. How much
// a recursion takes depends on whether the engine has compiled it yet, and
// the caller may be deep in a recursion of its own.
@external(javascript, "./stack_ffi.mjs", "near_stack_limit")
fn near_stack_limit(callback: fn() -> a) -> a {
  callback()
}

fn repeat(text: String, count: Int) -> BitArray {
  bit_array.from_string(string.repeat(text, count))
}

fn essence(result: Result(mimetype.MimeType, Nil)) -> Result(String, Nil) {
  result.map(result, mimetype.essence)
}

// What every detection function says about `bytes`.
fn detected(bytes: BitArray) -> List(Result(String, Nil)) {
  [
    mimetype.detect(bytes),
    mimetype.detect_signature_only(bytes),
    mimetype.detect_with_extension(bytes, "bin"),
    mimetype.detect_with_filename(bytes, "upload.bin"),
  ]
  |> list.map(essence)
  |> list.unique
}

// ---------------------------------------------------------------------------
// OLE compound files
// ---------------------------------------------------------------------------

pub fn large_ole_file_without_a_known_stream_test() {
  let filler = ["\u{0}", " ", "a", "W\u{0}"]
  use text <- list.each(filler)
  let bytes = <<ole_header:bits, repeat(text, size):bits>>
  assert near_stack_limit(fn() { detected(bytes) })
    == [Ok("application/x-ole-storage")]
}

pub fn large_ole_file_with_a_late_stream_name_test() {
  let name = <<"PowerPoint Document":utf16-little>>
  let bytes = fn(padding) {
    <<
      ole_header:bits,
      repeat("\u{0}", padding):bits,
      name:bits,
      repeat("\u{0}", size):bits,
    >>
  }
  // The header takes 8 bytes and the name 38, so with 3026 bytes between
  // them the name ends where the 3072 bytes that detection reads end.
  let types =
    near_stack_limit(fn() { #(detected(bytes(3026)), detected(bytes(3027))) })
  assert types.0 == [Ok("application/vnd.ms-powerpoint")]
  assert types.1 == [Ok("application/x-ole-storage")]
}

// ---------------------------------------------------------------------------
// Extensions
// ---------------------------------------------------------------------------

pub fn extension_with_many_leading_dots_test() {
  let dots = string.repeat(".", size)
  assert mimetype.extension_to_mime_type(dots) == Error(Nil)
  assert essence(mimetype.extension_to_mime_type(dots <> "png"))
    == Ok("image/png")
  assert essence(mimetype.detect_with_extension(<<0>>, dots <> "png"))
    == Ok("image/png")
}

pub fn combining_mark_after_a_leading_dot_test() {
  // The dot and the mark form one grapheme, and both are dropped.
  assert essence(mimetype.extension_to_mime_type(".\u{0301}png"))
    == Ok("image/png")
  assert essence(mimetype.extension_to_mime_type("..\u{0301}.png"))
    == Ok("image/png")
}

// ---------------------------------------------------------------------------
// Called with little stack left
// ---------------------------------------------------------------------------

// Detection reads at most 3072 bytes, so these recursions were bounded and
// overflowed only when the caller had used most of the stack already.

pub fn long_json_with_little_stack_test() {
  let inputs = [
    repeat("[", 256),
    <<repeat("[", 255):bits, repeat("1,", size):bits>>,
    <<repeat("{\"a\":", 255):bits, repeat("1,", size):bits>>,
    <<"[":utf8, repeat("1,", size):bits>>,
    <<"[":utf8, repeat("\"a\", ", size):bits>>,
    <<"{":utf8, repeat("\"a\":1,", size):bits>>,
    <<"[":utf8, repeat("1,", 1000):bits, "1]":utf8>>,
    <<repeat("[", 256):bits, repeat("]", 256):bits>>,
  ]
  let expected = [
    [Ok("application/json")],
    [Ok("application/json")],
    [Ok("text/plain"), Error(Nil)],
    [Ok("application/json")],
    [Ok("application/json")],
    [Ok("application/json")],
    [Ok("application/json")],
    [Ok("application/json")],
  ]
  assert near_stack_limit(fn() { list.map(inputs, detected) }) == expected
}

pub fn many_comments_with_little_stack_test() {
  let bytes = fn(comments) {
    <<repeat("<!---->", comments):bits, "<html>":utf8>>
  }
  // 438 comments and the tag take 3072 bytes.
  let types =
    near_stack_limit(fn() { #(detected(bytes(438)), detected(bytes(size))) })
  assert types.0 == [Ok("text/html")]
  assert types.1 == [Ok("text/plain"), Error(Nil)]
}

pub fn long_text_charset_with_little_stack_test() {
  let inputs = [
    repeat(" ", size),
    repeat("a", size),
    repeat("é", size),
    <<repeat(" ", 1000):bits, "<meta charset=\"":utf8>>,
  ]
  assert near_stack_limit(fn() { list.map(inputs, mimetype.detect_charset) })
    == [Ok("us-ascii"), Ok("us-ascii"), Ok("utf-8"), Ok("us-ascii")]
}

// ---------------------------------------------------------------------------
// Time
// ---------------------------------------------------------------------------

@external(erlang, "bench_ffi", "monotonic_ns")
@external(javascript, "./bench_ffi.mjs", "monotonic_ns")
fn monotonic_ns() -> Int

fn elapsed(callback: fn() -> a) -> Int {
  let start = monotonic_ns()
  let _ = callback()
  monotonic_ns() - start
}

fn fastest(callback: fn() -> a) -> Int {
  [elapsed(callback), elapsed(callback), elapsed(callback)]
  |> list.fold(elapsed(callback), int.min)
}

// Whether `callback` takes at most 40 times as long as cutting `text`
// into graphemes, which reads the text once. Reading the rest of the
// text again for every character takes hundreds of times as long.
fn is_linear(text: String, callback: fn(String) -> a) -> Bool {
  let unit = fastest(fn() { string.to_graphemes(text) })
  fastest(fn() { callback(text) }) <= 40 * unit
}

pub fn long_headers_parse_in_linear_time_test() {
  let size = 40_000
  let headers = [
    "text/html;a=" <> string.repeat("b", size),
    "text/html;a=\"" <> string.repeat("\\\"", size / 2) <> "\"",
    "text/html;a=" <> string.repeat("é", size),
    "text/html" <> string.repeat(";a=b", size / 4),
    "text/html;a=b" <> string.repeat(" ", size) <> "c",
    "text/" <> string.repeat("b", size),
  ]
  use header <- list.each(headers)
  assert is_linear(header, mimetype.parse)
  assert is_linear(header, mimetype.parse_strict)
  assert is_linear(header, accept.parse)
}

pub fn long_quoted_value_is_written_in_linear_time_test() {
  let value = string.repeat("\\\"", 20_000)
  let header = "text/html; a=\"" <> value <> "\""
  let assert Ok(mime) = mimetype.parse(header)
  assert mimetype.to_string(mime) == header
  assert is_linear(header, fn(_) { mimetype.to_string(mime) })
}

pub fn long_accept_lists_parse_in_linear_time_test() {
  let size = 40_000
  assert is_linear(string.repeat("text/html;q=0.5,", size / 16), accept.parse)
  assert is_linear(string.repeat("gzip;q=0.5,", size / 11), accept.parse_values)
  assert is_linear(
    "gzip;q=0.5" <> string.repeat(" ", size) <> "x",
    accept.parse_values,
  )
}

pub fn long_file_names_are_read_in_linear_time_test() {
  let spaces = "p" <> string.repeat(" ", 40_000) <> "ng"
  assert is_linear(spaces, mimetype.extension_to_mime_type)
  assert is_linear("x." <> spaces, mimetype.filename_to_mime_type)
  assert is_linear("x." <> spaces <> " ", mimetype.filename_to_mime_type)
}
