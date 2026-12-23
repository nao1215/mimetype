//// Metamorphic relations for parsing and detection.
////
//// - `to_string` then `parse` gives back the same `MimeType` for any
////   header that parses, including quoted values with `"`, `\`, `;` and
////   spaces, and serialising twice is a no-op.
//// - Detection only looks at the first 3072 bytes: anything appended
////   after them never changes the answer.
//// - Bits after the last whole byte never change the answer.

import gleam/bit_array
import gleam/list
import gleam/result
import gleam/string
import metamon
import metamon/generator.{type Generator}
import mimetype

fn param_value_gen() -> Generator(String) {
  generator.list_of(
    generator.element_of([
      "a", "Z", "0", "-", ".", " ", ";", ",", "\"", "\\", "=", "/", "\t",
      "\u{00E9}",
    ]),
    generator.range(from: 0, to: 8),
  )
  |> generator.map(string.concat)
}

fn quote(value: String) -> String {
  "\""
  <> value
  |> string.replace("\\", "\\\\")
  |> string.replace("\"", "\\\"")
  <> "\""
}

fn header_gen() -> Generator(String) {
  generator.tuple2(
    generator.element_of([
      "text/plain", "TEXT/Html", "application/json", "image/svg+xml",
      "multipart/form-data",
    ]),
    generator.list_of(
      generator.tuple3(
        generator.element_of(["charset", "Boundary", "q", "x-a"]),
        param_value_gen(),
        generator.element_of(["; ", ";", " ; "]),
      ),
      generator.range(from: 0, to: 3),
    ),
  )
  |> generator.map(fn(t) {
    let #(essence, params) = t
    list.fold(params, essence, fn(acc, p) {
      let #(key, value, sep) = p
      acc <> sep <> key <> "=" <> quote(value)
    })
  })
}

pub fn to_string_round_trips_through_parse_test() -> Nil {
  metamon.forall(header_gen(), fn(header) {
    let assert Ok(parsed) = mimetype.parse(header)
    let wire = mimetype.to_string(parsed)
    assert mimetype.parse(wire) == Ok(parsed)
    assert mimetype.parse_strict(wire) == Ok(parsed)
    assert mimetype.to_string(parsed) == wire
  })
}

pub fn generated_headers_always_parse_test() -> Nil {
  // Every generated header is a valid quoted-string form, so a parse
  // error here is a parser bug rather than bad input.
  metamon.forall(header_gen(), fn(header) {
    assert mimetype.parse(header) |> result.is_ok
  })
}

fn signature_gen() -> Generator(BitArray) {
  generator.element_of([
    <<0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A>>,
    <<0xFF, 0xD8, 0xFF, 0xE0>>,
    <<"%PDF-1.7":utf8>>,
    <<0x50, 0x4B, 0x03, 0x04>>,
    <<"GIF89a":utf8>>,
    <<"<!DOCTYPE html>":utf8>>,
    <<"<?xml version=\"1.0\"?><svg>":utf8>>,
    <<"{\"a\": 1}":utf8>>,
    <<0xEF, 0xBB, 0xBF, "hi":utf8>>,
    <<"plain text":utf8>>,
    <<>>,
  ])
}

pub fn detect_only_reads_the_first_3072_bytes_test() -> Nil {
  metamon.forall(
    generator.tuple3(
      signature_gen(),
      generator.bit_array(generator.range(from: 0, to: 40)),
      generator.bit_array(generator.range(from: 1, to: 16)),
    ),
    fn(input) {
      let #(signature, tail, junk) = input
      let head = bit_array.append(signature, tail)
      let padding_size = 3072 - bit_array.byte_size(head)
      let padded = bit_array.append(head, <<0:size({ padding_size * 8 })>>)
      // Bytes appended after the first 3072 are never read.
      assert mimetype.detect(bit_array.append(padded, junk))
        == mimetype.detect(padded)
    },
  )
}

pub fn bits_after_the_last_byte_never_change_detection_test() -> Nil {
  metamon.forall(
    generator.tuple3(
      signature_gen(),
      generator.bit_array(generator.range(from: 0, to: 40)),
      generator.element_of([1, 2, 3, 4, 5, 6, 7]),
    ),
    fn(input) {
      let #(signature, tail, size) = input
      let bytes = bit_array.append(signature, tail)
      let bits = <<bytes:bits, 1:size(size)>>
      assert mimetype.detect(bits) == mimetype.detect(bytes)
      assert mimetype.detect_signature_only(bits)
        == mimetype.detect_signature_only(bytes)
      assert mimetype.detect_charset(bits) == mimetype.detect_charset(bytes)
    },
  )
}
