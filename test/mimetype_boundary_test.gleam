//// Boundary cases found by mutation testing: each one fails when a
//// comparison, a range end or a boolean operator in `src/` is changed.

import gleam/bit_array
import gleam/list
import gleam/result
import gleam/string
import mimetype
import mimetype/accept

fn mt(s: String) -> mimetype.MimeType {
  let assert Ok(value) = mimetype.parse(s)
  value
}

fn ascii(count: Int) -> BitArray {
  bit_array.from_string(string.repeat("a", count))
}

fn charset(bytes: BitArray) -> Result(String, Nil) {
  mimetype.detect_charset(bytes)
}

// ---------------------------------------------------------------------------
// UTF-8 scan
// ---------------------------------------------------------------------------

pub fn utf8_two_byte_lead_range_test() {
  // U+0080 starts with C2 and U+07FF with DF, the ends of the range.
  assert charset(<<"a\u{0080}":utf8>>) == Ok("utf-8")
  assert charset(<<"a\u{07FF}":utf8>>) == Ok("utf-8")
  assert charset(<<"a":utf8, 0xC1, 0xBF>>) == Error(Nil)
  assert charset(<<"a":utf8, 0x80>>) == Error(Nil)
}

pub fn utf8_three_byte_lead_range_test() {
  // U+0800 starts with E0 and U+FFFD with EF, the ends of the range.
  assert charset(<<"a\u{0800}":utf8>>) == Ok("utf-8")
  assert charset(<<"a\u{FFFD}":utf8>>) == Ok("utf-8")
}

pub fn utf8_four_byte_sequence_bounds_test() {
  assert charset(<<"a\u{10000}":utf8>>) == Ok("utf-8")
  assert charset(<<"a\u{10FFFF}":utf8>>) == Ok("utf-8")
  assert charset(<<"a":utf8, 0xF5, 0x80, 0x80, 0x80>>) == Error(Nil)
  assert charset(<<"a":utf8, 0xF0, 0x9F, 0x41, 0x80>>) == Error(Nil)
  assert charset(<<"a":utf8, 0xF0, 0x9F, 0xC0, 0x80>>) == Error(Nil)
  assert charset(<<"a":utf8, 0xF0, 0x9F, 0x98, 0x41>>) == Error(Nil)
  assert charset(<<"a":utf8, 0xF0, 0x9F, 0x98, 0xC0>>) == Error(Nil)
}

// Input longer than 3072 bytes whose scanned part ends with `tail`.
fn cut(tail: BitArray) -> BitArray {
  let size = bit_array.byte_size(tail)
  <<ascii(3072 - size):bits, tail:bits, "zz":utf8>>
}

pub fn sequence_cut_by_the_limit_must_be_a_valid_start_test() {
  // One byte left: a lead byte from C2 to F4.
  assert charset(cut(<<0xC2>>)) == Ok("utf-8")
  assert charset(cut(<<0xF4>>)) == Ok("utf-8")
  assert charset(cut(<<0xC1>>)) == Error(Nil)
  assert charset(cut(<<0xF5>>)) == Error(Nil)
  // Two bytes: a three- or four-byte lead and an allowed second byte.
  assert charset(cut(<<0xE0, 0xA0>>)) == Ok("utf-8")
  assert charset(cut(<<0xF4, 0x8F>>)) == Ok("utf-8")
  assert charset(cut(<<0xE0, 0x80>>)) == Error(Nil)
  assert charset(cut(<<0xF4, 0x90>>)) == Error(Nil)
  assert charset(cut(<<0xDF, 0xBF>>)) == Ok("utf-8")
  assert charset(cut(<<0xF5, 0x80>>)) == Error(Nil)
  // Three bytes: a four-byte lead, an allowed second byte and a
  // continuation byte.
  assert charset(cut(<<0xF0, 0x90, 0x80>>)) == Ok("utf-8")
  assert charset(cut(<<0xF4, 0x8F, 0xBF>>)) == Ok("utf-8")
  assert charset(cut(<<0xF0, 0x90, 0x7F>>)) == Error(Nil)
  assert charset(cut(<<0xF0, 0x90, 0xC0>>)) == Error(Nil)
  assert charset(cut(<<0xF0, 0x80, 0x80>>)) == Error(Nil)
  assert charset(cut(<<0xF5, 0x80, 0x80>>)) == Error(Nil)
  assert charset(cut(<<0xEF, 0xBF, 0x41>>)) == Error(Nil)
}

pub fn invalid_byte_well_before_the_limit_test() {
  assert charset(<<ascii(3000):bits, 0xFF, ascii(100):bits>>) == Error(Nil)
}

// ---------------------------------------------------------------------------
// Declarations in the first 1024 bytes
// ---------------------------------------------------------------------------

// A `<meta>` whose closing quote is at byte `end` (counting from 0).
fn meta_ending_at(end: Int) -> BitArray {
  let tag = <<"<meta charset=\"koi8-r\"":utf8>>
  let padding = end + 1 - bit_array.byte_size(tag)
  <<ascii(padding):bits, tag:bits, ">":utf8>>
}

pub fn meta_charset_must_end_within_1024_bytes_test() {
  assert charset(meta_ending_at(1023)) == Ok("koi8-r")
  assert charset(meta_ending_at(1024)) == Ok("us-ascii")
}

pub fn bytes_above_0x7f_do_not_hide_a_declaration_test() {
  assert charset(<<"<html>":utf8, 0x80, "<meta charset=\"koi8-r\">":utf8>>)
    == Ok("koi8-r")
  assert charset(<<"<?xml version=\"1.0\" encoding=\"koi8-r\"?>":utf8, 0xFF>>)
    == Ok("koi8-r")
}

pub fn meta_must_be_followed_by_a_space_or_slash_test() {
  assert charset(<<"<metadata charset=\"koi8-r\">":utf8>>) == Ok("us-ascii")
  assert charset(<<"<meta/charset=\"koi8-r\">":utf8>>) == Ok("koi8-r")
  assert charset(<<"<meta\tcharset=koi8-r>":utf8>>) == Ok("koi8-r")
}

// ---------------------------------------------------------------------------
// Accept
// ---------------------------------------------------------------------------

// A parameter without `=` is not a weight; the lenient MIME parser drops
// it from the range.
pub fn parameter_without_a_value_is_not_a_weight_test() {
  assert accept.parse("text/html;level")
    == Ok([accept.AcceptItem(accept.Specific(mt("text/html")), 1.0)])
  assert accept.parse_values("gzip;level")
    == Ok([accept.ValueItem("gzip", 1.0)])
}

pub fn first_weight_decides_test() {
  assert accept.parse("text/html;q=0.5;q=0.9")
    |> result.map(list.map(_, fn(item) { item.quality }))
    == Ok([0.5])
}

// ---------------------------------------------------------------------------
// Tokens and predicates
// ---------------------------------------------------------------------------

// A value made of token characters is written without quotes. The ends
// of the letter and digit ranges are token characters.
pub fn token_character_range_ends_test() {
  list.each(["AZ", "az", "09", "!#$%&'*+-.^_`|~"], fn(value) {
    assert mimetype.to_string(mt("text/plain; a=" <> value))
      == "text/plain; a=" <> value
  })
  list.each(["@", "[", "`a{", "/", ":"], fn(value) {
    assert mimetype.to_string(mt("text/plain; a=\"" <> value <> "\""))
      == "text/plain; a=\"" <> value <> "\""
  })
}

pub fn is_text_for_sql_and_ecmascript_test() {
  assert mimetype.is_text(mt("application/sql"))
  assert mimetype.is_text(mt("application/x-sql"))
  assert mimetype.is_text(mt("application/ecmascript"))
  assert mimetype.is_text(mt("application/javascript"))
}

// ---------------------------------------------------------------------------
// Signatures
// ---------------------------------------------------------------------------

fn detected(bytes: BitArray) -> Result(String, Nil) {
  mimetype.detect(bytes) |> result.map(mimetype.to_string)
}

// The Matroska DocType element has to start in the first 256 bytes.
pub fn ebml_doc_type_search_window_test() {
  let doc_type = <<0x42, 0x82, 0x88, "matroska":utf8>>
  let at = fn(offset) {
    <<0x1A, 0x45, 0xDF, 0xA3, 0:size({ offset - 4 } * 8), doc_type:bits>>
  }
  assert detected(at(255)) == Ok("video/matroska")
  assert detected(at(256)) == Error(Nil)
  assert detected(at(300)) == Error(Nil)
}

// Zstandard frames for format versions 0.2 to 0.8 (first byte 0x22 to
// 0x28) and skippable frames (0x50 to 0x5F).
pub fn zstd_magic_ranges_test() {
  assert detected(<<0x22, 0xB5, 0x2F, 0xFD, 0>>) == Ok("application/zstd")
  assert detected(<<0x28, 0xB5, 0x2F, 0xFD, 0>>) == Ok("application/zstd")
  assert detected(<<0x50, 0x2A, 0x4D, 0x18, 0>>) == Ok("application/zstd")
  assert detected(<<0x5F, 0x2A, 0x4D, 0x18, 0>>) == Ok("application/zstd")
  list.each([0x21, 0x29], fn(first) {
    assert detected(<<first, 0xB5, 0x2F, 0xFD, 0>>) != Ok("application/zstd")
  })
  list.each([0x4F, 0x60], fn(first) {
    assert detected(<<first, 0x2A, 0x4D, 0x18, 0>>) != Ok("application/zstd")
  })
}

fn zip_entry(name: String, extra: BitArray, data: BitArray) -> BitArray {
  let name = bit_array.from_string(name)
  <<
    "PK":utf8,
    0x03,
    0x04,
    0:size(112),
    bit_array.byte_size(data):32-little,
    bit_array.byte_size(data):32-little,
    bit_array.byte_size(name):16-little,
    bit_array.byte_size(extra):16-little,
    name:bits,
    extra:bits,
    data:bits,
  >>
}

// The walk steps over each entry's name, extra field and data.
pub fn zip_walk_skips_extra_fields_and_data_test() {
  let first = zip_entry("a.class", <<1, 2, 3, 4>>, <<"hello":utf8>>)
  let manifest = zip_entry("META-INF/MANIFEST.MF", <<>>, <<>>)
  assert detected(<<first:bits, manifest:bits>>)
    == Ok("application/java-archive")
}

// Up to 20 entries are read.
pub fn zip_walk_reads_twenty_entries_test() {
  let filler = fn(count) {
    list.repeat(zip_entry("f", <<>>, <<>>), count) |> bit_array.concat
  }
  let manifest = zip_entry("META-INF/MANIFEST.MF", <<>>, <<>>)
  assert detected(<<filler(19):bits, manifest:bits>>)
    == Ok("application/java-archive")
  assert detected(<<filler(20):bits, manifest:bits>>) == Ok("application/zip")
}

// An entry with an empty name ends the walk.
pub fn zip_walk_stops_at_an_empty_name_test() {
  let empty = zip_entry("", <<>>, <<>>)
  let manifest = zip_entry("META-INF/MANIFEST.MF", <<>>, <<>>)
  assert detected(<<empty:bits, manifest:bits>>) == Ok("application/zip")
}

// A byte order mark is part of the name.
pub fn zip_entry_name_with_a_byte_order_mark_test() {
  let types = zip_entry("[Content_Types].xml", <<>>, <<>>)
  let word = fn(name) { zip_entry(name, <<>>, <<>>) }
  assert detected(<<types:bits, word("word/a"):bits>>)
    == Ok(
      "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    )
  assert detected(<<types:bits, word("\u{FEFF}word/a"):bits>>)
    == Ok("application/zip")
}

// A value nested more than 256 levels deep is not JSON.
pub fn json_depth_limit_test() {
  let open = fn(count) { bit_array.from_string(string.repeat("[", count)) }
  assert detected(open(256)) == Ok("application/json")
  assert detected(open(257)) == Ok("text/plain")
}

// RFC 8259: a number starts with `-` or a digit, and may have an
// exponent with `e` or `E`.
pub fn json_number_grammar_test() {
  assert detected(<<"[0]":utf8>>) == Ok("application/json")
  assert detected(<<"[9]":utf8>>) == Ok("application/json")
  assert detected(<<"[1e5, 1E5, -2.5e-3]":utf8>>) == Ok("application/json")
  assert detected(<<"[.5]":utf8>>) == Ok("text/plain")
  assert detected(<<"[e]":utf8>>) == Ok("text/plain")
  assert detected(<<"[-]":utf8>>) == Ok("text/plain")
}

// A literal cut off by the end of the input still counts; a wrong one
// does not.
pub fn json_literal_prefix_test() {
  assert detected(<<"[tr":utf8>>) == Ok("application/json")
  assert detected(<<"[fals":utf8>>) == Ok("application/json")
  assert detected(<<"[n":utf8>>) == Ok("application/json")
  assert detected(<<"[tx":utf8>>) == Ok("text/plain")
  assert detected(<<"[nul]":utf8>>) == Ok("text/plain")
}

pub fn html_tag_terminators_and_case_test() {
  list.each(["\t", "\n", "\u{000C}", "\r", " ", ">"], fn(terminator) {
    assert detected(bit_array.from_string("<html" <> terminator))
      == Ok("text/html")
  })
  assert detected(<<"<A href=x>":utf8>>) == Ok("text/html")
  assert detected(<<"<HTML>":utf8>>) == Ok("text/html")
  assert detected(<<"<htmx>":utf8>>) == Ok("text/plain")
}

// Prefix matching needs 2 to 8 letters.
pub fn primary_language_subtag_length_test() {
  let value = fn(header, offers) {
    let assert Ok(items) = accept.parse_values(header)
    accept.negotiate_value(items, offers)
  }
  assert value("abcdefgh", ["abcdefgh-x"]) == Ok("abcdefgh-x")
  assert value("abcdefghi", ["abcdefghi-x"]) == Error(Nil)
  assert value("x;q=0, *", ["x-gzip"]) == Ok("x-gzip")
}

// Bytes above 0x7F count toward the 1024-byte declaration window.
pub fn high_bytes_count_toward_the_declaration_window_test() {
  let japanese = bit_array.from_string(string.repeat("あ", 342))
  assert charset(<<japanese:bits, "<meta charset=\"koi8-r\">":utf8>>)
    == Ok("utf-8")
}

pub fn zlib_flag_bytes_test() {
  list.each([0x01, 0x5E, 0x9C, 0xDA], fn(flags) {
    assert detected(<<0x78, flags, 0x00>>) == Ok("application/zlib")
  })
  assert detected(<<0x78, 0x02, 0x00>>) != Ok("application/zlib")
}

// A backslash in a quoted-string escapes one character only, so the
// closing quote after `\\` still ends the string and the separators
// after it split again.
pub fn escape_in_a_quoted_value_covers_one_character_test() {
  let assert Ok(parsed) = mimetype.parse("text/plain; a=\"x\\\\\"; b=c")
  assert mimetype.parameter(parsed, "a") == Ok("x\\")
  assert mimetype.parameter(parsed, "b") == Ok("c")
  let assert Ok(items) = accept.parse("text/plain;a=\"\\\\\", text/html")
  assert list.length(items) == 2
}

// ---------------------------------------------------------------------------
// JSON
// ---------------------------------------------------------------------------

pub fn json_nesting_counts_open_containers_only_test() {
  let siblings = fn(container) {
    <<
      "[":utf8,
      bit_array.from_string(string.repeat(container <> ",", 300)):bits,
      "1]":utf8,
    >>
  }
  assert mimetype.detect(siblings("[]")) == Ok(mt("application/json"))
  assert mimetype.detect(siblings("{}")) == Ok(mt("application/json"))
}

pub fn json_cut_inside_a_member_name_test() {
  assert mimetype.detect(<<"{\"na":utf8>>) == Ok(mt("application/json"))
  assert mimetype.detect(<<"{\"name\"":utf8>>) == Ok(mt("application/json"))
  assert mimetype.detect(<<"{\"name\" 1":utf8>>) == Ok(mt("text/plain"))
}

// ---------------------------------------------------------------------------
// Combining marks
// ---------------------------------------------------------------------------

// A separator, a quote or a space that carries a combining mark is another
// character in a header.
pub fn header_separator_with_a_combining_mark_test() {
  let mark = "\u{0301}"
  assert mimetype.parse("a/b; x=1;" <> mark <> " y=2")
    == mimetype.parse("a/b; x=\"1;" <> mark <> " y=2\"")
  assert mimetype.parse_strict("a/b; x=" <> mark)
    == Error(mimetype.MalformedParameter("x=" <> mark))
  assert mimetype.parse("a/b; x=" <> mark) == mimetype.parse("a/b")
  assert mimetype.parse("a/b; x= " <> mark)
    |> result.try(fn(mime) {
      mimetype.parameter(mime, "x")
      |> result.replace_error(mimetype.EmptyMimeType)
    })
    == Ok(" " <> mark)
  assert mimetype.parse(" " <> mark)
    == Error(mimetype.InvalidMimeType(" " <> mark))
  assert accept.parse_values("a; q=0.5, b;" <> mark <> "q=0.5")
    == Ok([
      accept.ValueItem("a", 0.5),
      accept.ValueItem("b;" <> mark <> "q=0.5", 1.0),
    ])
  assert accept.parse_values("a;" <> " " <> mark)
    == Ok([accept.ValueItem("a", 1.0)])
  assert accept.parse_values(" " <> mark)
    == Ok([accept.ValueItem(" " <> mark, 1.0)])
  assert accept.parse("a/b;q=" <> mark <> "0.5")
    == Ok([accept.AcceptItem(accept.Specific(mt("a/b")), 1.0)])
}

// U+0600 forms one grapheme with the character after it, which stays a
// separator or a space, except for the `;` between parameters.
pub fn header_separator_after_a_prepended_mark_test() {
  let mark = "\u{0600}"
  assert mimetype.parse("a/b; x" <> mark <> "=1")
    == Error(mimetype.InvalidParameterName("x" <> mark))
  assert mimetype.parse("a/b; x" <> mark <> " =1")
    == Error(mimetype.InvalidParameterName("x" <> mark))
  assert mimetype.parse("a/b; x=1" <> mark <> " ")
    == mimetype.parse("a/b; x=1" <> mark)
  assert mimetype.parse("a/b; x=1" <> mark <> ";y=2")
    == mimetype.parse("a/b; x=\"1" <> mark <> ";y=2\"")
  assert accept.parse_values("a" <> mark <> ";q=0.5")
    == Ok([accept.ValueItem("a" <> mark, 0.5)])
}

// The characters before a separator or a quote decide only when they join
// it, however many there are.
pub fn wide_characters_around_a_separator_test() {
  let prepended = [
    "\u{0600}\u{0600}", "日本\u{0600}", "\u{110BD}", "é\u{110BD}\u{0600}",
  ]
  list.each(prepended, fn(text) {
    assert accept.parse_values(text <> ";q=0.5")
      == Ok([accept.ValueItem(text, 0.5)])
    assert mimetype.parse("a/b;x=" <> text <> ";y=2")
      == mimetype.parse("a/b;x=\"" <> text <> ";y=2\"")
  })
  list.each(["日", "日本", "é", "\u{1F600}", "e\u{0301}", "日\u{0301}"], fn(text) {
    assert mimetype.parse("a/b;x=" <> text <> ";y=\"" <> text <> "\"")
      == mimetype.parse("a/b; x=\"" <> text <> "\" ; y=" <> text)
    assert mimetype.to_string(mt("a/b;x=\"" <> text <> "\\\"\""))
      == "a/b; x=\"" <> text <> "\\\"\""
  })
  list.each(["\u{0301}\u{0302}", "\u{0301}\u{1F3FB}"], fn(marks) {
    assert mimetype.parse("a/b;x=1;" <> marks <> "y=2")
      == mimetype.parse("a/b;x=\"1;" <> marks <> "y=2\"")
  })
}

pub fn quote_with_a_combining_mark_test() {
  use mark <- list.each(["\u{0300}", "\u{0301}", "\u{200D}"])
  let header = "a/b; x=\"1\"" <> mark <> ";\\\"2\""
  assert mimetype.parameter(mt(header), "x") == Ok("1\"" <> mark <> ";\"2")
  assert mimetype.to_string(mt(header)) == header
}

pub fn every_whitespace_character_is_trimmed_test() {
  let whitespace = [
    " ", "\t", "\n", "\r", "\r\n", "\u{000B}", "\f", "\u{0085}", "\u{200E}",
    "\u{200F}", "\u{2028}", "\u{2029}",
  ]
  use space <- list.each(whitespace)
  let around = fn(text) { space <> space <> text <> space <> space }
  assert mimetype.parse(space) == Error(mimetype.EmptyMimeType)
  assert mimetype.parse(
      around("a/b") <> ";" <> around("x") <> "=" <> around("1"),
    )
    == mimetype.parse("a/b;x=1")
  assert accept.parse_values(around("a") <> "," <> around(""))
    == Ok([accept.ValueItem("a", 1.0)])
  assert mimetype.extension_to_mime_type(around("png"))
    == mimetype.extension_to_mime_type("png")
  assert mimetype.extension_to_mime_type("p" <> space <> "ng") == Error(Nil)
}

// In a path the separators count whatever follows them, and a mark after
// the last dot makes the extension an unknown one, like any other junk.
pub fn path_separator_with_a_combining_mark_test() {
  let png = mimetype.extension_to_mime_type("png")
  use mark <- list.each(["\u{0301}", "\u{200D}", "\u{0903}", "\u{0001}"])
  use name <- list.each([
    "x." <> mark <> "png",
    "x.." <> mark <> "png",
    "x.." <> mark <> " png",
    "x.png" <> mark,
    "x#" <> mark <> ".png",
    "x?" <> mark <> ".png",
    "a.png/" <> mark <> "x",
    "a.png\\" <> mark <> "x",
    "a/" <> mark <> "png",
  ])
  assert mimetype.filename_to_mime_type(name) == Error(Nil)
  assert mimetype.filename_to_mime_type("a/" <> mark <> "x.png") == png
  assert mimetype.filename_to_mime_type("a\\" <> mark <> "x.png") == png
  assert mimetype.filename_to_mime_type("x." <> mark <> ".png") == png
  assert mimetype.filename_to_mime_type("x. png ") == png
}

pub fn longest_extension_test() {
  let type_ = mimetype.parse("message/disposition-notification")
  let extension = "disposition-notification"
  assert mimetype.extension_to_mime_type(extension)
    == result.replace_error(type_, Nil)
  assert mimetype.filename_to_mime_type("x." <> string.uppercase(extension))
    == result.replace_error(type_, Nil)
  // The Kelvin sign is a capital k.
  assert mimetype.extension_to_mime_type("m\u{212A}v")
    == mimetype.extension_to_mime_type("mkv")
  assert mimetype.extension_to_mime_type(string.repeat("a", 1000)) == Error(Nil)
}

pub fn only_the_name_and_the_extension_of_a_path_count_test() {
  let png = mimetype.extension_to_mime_type("png")
  assert mimetype.filename_to_mime_type("a.b/c\\d.e.png") == png
  assert mimetype.filename_to_mime_type("a.b\\c/d.e.png") == png
  assert mimetype.filename_to_mime_type("x.png?y.gif#z?w.gif") == png
  assert mimetype.filename_to_mime_type("x.png#y.gif?z/w.gif#") == png
  assert mimetype.filename_to_mime_type("a..png") == png
  use name <- list.each(["", ".", "..", ".png", "a/.png", "a.png/", "a.png."])
  assert mimetype.filename_to_mime_type(name) == Error(Nil)
}

// ---------------------------------------------------------------------------
// Bit arrays that end inside a byte
// ---------------------------------------------------------------------------

// Detection reads whole bytes, so what is left of the last one is ignored.
pub fn bits_after_the_last_byte_are_ignored_test() {
  let inputs = [
    <<>>,
    <<0x89, "PNG":utf8, 0x0D, 0x0A, 0x1A, 0x0A>>,
    <<0x1F, 0x8B>>,
    <<"hello":utf8>>,
    <<"[1,2]":utf8>>,
    <<"{\"a\":":utf8>>,
    <<"<svg>":utf8>>,
    <<"PK":utf8, 3, 4, 0:size(208)>>,
    <<0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1>>,
    <<"héé":utf8>>,
    <<"h":utf8, 0xE3>>,
    ascii(3071),
    ascii(3072),
    <<ascii(3071):bits, 0>>,
    <<ascii(3072):bits, 0>>,
    <<ascii(3071):bits, 0xE3>>,
  ]
  use bytes <- list.each(inputs)
  use size <- list.each([1, 3, 7])
  let bits = <<bytes:bits, 0:size(size)>>
  assert mimetype.detect(bits) == mimetype.detect(bytes)
  assert mimetype.detect_signature_only(bits)
    == mimetype.detect_signature_only(bytes)
  assert mimetype.detect_with_extension(bits, "png")
    == mimetype.detect_with_extension(bytes, "png")
  assert mimetype.detect_with_filename(bits, "a.csv")
    == mimetype.detect_with_filename(bytes, "a.csv")
  assert charset(bits) == charset(bytes)
}
