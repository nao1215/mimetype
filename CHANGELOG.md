# Changelog

## [Unreleased]

## [0.29.3] - 2026-12-24

### Fixed

- `parse`, `parse_strict`, `to_string`, `accept.parse` and `accept.parse_values` got much slower and used much more memory as the input grew. On JavaScript a 100,000-character header took about two seconds and 3 GB, and a quoted value of that length could run out of memory. The time and memory now grow in step with the length on both targets.
- On JavaScript, a header or a file name with a long run of spaces before its last characters could keep `parse`, `extension_to_mime_type` or `filename_to_mime_type` busy for many seconds.
- On JavaScript, a space or a separator followed by a combining mark was read differently in MIME types and `Accept` headers than on Erlang. Both targets now treat the pair as one character that is not a space or a separator.
- `filename_to_mime_type` and `detect_with_filename` returned a type on Erlang and `Error(Nil)` on JavaScript for some file names with a combining mark after a dot, such as `"x..\u{301} png"`. Both now return `Error(Nil)`, because the mark makes the extension an unknown one.
- The detection functions did not recognise a file on Erlang when the bit array ended inside a byte, so a PNG image was reported as `text/plain`. `detect_charset` returned `Error(Nil)` for such input on both targets. The bits after the last whole byte are now ignored.
- On JavaScript, a ZIP archive with an entry name that starts with a byte order mark could be reported as a Word, Excel or PowerPoint file. It is now `application/zip`, as on Erlang.

## [0.29.2] - 2026-12-23

### Fixed

- On JavaScript, the detection functions threw `RangeError` for an OLE file (the format of `.doc` and `.xls`) of more than about 2,500 bytes with no known stream name near the start. They now return the same type as on Erlang.
- On JavaScript, `extension_to_mime_type` and `detect_with_extension` threw `RangeError` for an extension with more than about 3,000 leading dots. They now drop the dots, as on Erlang.
- On JavaScript, detection of long JSON arrays, repeated HTML comments and long text could throw `RangeError` when the caller had already used most of the call stack. It now needs only a small, fixed amount of stack.

## [0.29.1] - 2026-12-02

### Fixed

- Reverted the breaking change to `accept` in 0.29.0. `TypeWildcard(type_:)` and `AnyType` have their 0.28.x shape again, and `accept.parse`, `accept.prefer` and `accept.negotiate` behave as in 0.28.x: parameters on `type/*` and `*/*` ranges are ignored. The wildcard parameter matching from 0.29.0 is gone with it, because the 0.28.x types have nowhere to keep those parameters. The `gmi` and `gemini` extensions still map to `text/gemini`. Do not use 0.29.0.

## [0.29.0] - 2026-12-02

### Added

- The `gmi` and `gemini` extensions map to `text/gemini`, the gemtext format of the Gemini protocol. mime-db has no entry for it.

### Fixed

- `accept.parse` keeps the parameters of `type/*` and `*/*` ranges (RFC 9110 section 12.5.1). `TypeWildcard` gains a `parameters` field and `AnyType` becomes `AnyType(parameters:)`, which breaks code that pattern matches on them.
- `accept.negotiate` matches a wildcard range only against offers that carry its parameters, so `text/*;charset=utf-8` no longer accepts `text/plain;charset=iso-8859-1`. `charset` values are compared without regard to case, as for `type/subtype` ranges.
- `accept.prefer` and `accept.negotiate` rank a wildcard range with more parameters before one with fewer. Parameters order ranges of the same kind only, so `text/plain` still outranks `text/*;charset=utf-8`.

## [0.28.0] - 2026-11-23

### Removed

- `mimetype.is_zip_based` and `mimetype.is_xml_based`. Use `mimetype.is_a` with `application/zip` or `application/xml`. `text/xml` is now a kind of `application/xml` (RFC 7303 defines it as an alias), so one check covers both. `is_a(mime, text/xml)` is now `False` for `image/svg+xml` and the other `+xml` types, which are kinds of `application/xml`.
- The `extensions` field of `accept.AcceptItem`. RFC 9110 removed the accept-ext grammar; parameters after `q` now belong to the media range.

Before:

```gleam
mimetype.is_xml_based(mime)
```

After:

```gleam
let assert Ok(xml) = mimetype.parse("application/xml")
mimetype.is_a(mime, xml)
```

### Changed

Detection, extension lookup, `detect_charset` and the `Accept` negotiation were compared with Go's `gabriel-vasile/mimetype`, libmagic (`file --mime-type`) and Python's `mimetypes`, and each difference was settled against the format specification or the IANA registry.

- `detect` reports `text/plain` for any input without a signature that holds no binary data byte (0x00 to 0x08, 0x0B, 0x0E to 0x1A, 0x1C to 0x1F), as WHATWG MIME Sniffing defines it. UTF-8 and Latin-1 text used to give `Error(Nil)`. The check now reads all 3072 bytes instead of the first 1024, so a NUL byte at position 1500 rules out text.
- `detect` returns the IANA-registered type where one exists, which is also what the extension table returns: `application/zlib` (was `application/x-deflate`), `image/vnd.microsoft.icon` for icons (cursors stay `image/x-icon`), `application/vnd.rar` (was `application/x-rar-compressed`), `application/xml` for `<?xml` (was `text/xml`) and `video/matroska` (was `video/x-matroska`, RFC 9559). AIFF is `audio/x-aiff`, as in the extension table, since no AIFF type is registered.
- `extension_to_mime_type` returns `audio/flac` for `flac` (RFC 9639), `video/matroska` for `mkv`, `application/yaml` for `yaml` and `yml` (RFC 9512), `application/vnd.debian.binary-package` for `deb` and `udeb` (was `application/octet-stream`), `application/vnd.ms-asf` for `asf`, and `audio/wav` for `wav`, the type detection reports.
- `mime_type_to_extensions` knows an extension for every type detection reports except `application/x-elf`, `application/x-ole-storage` and `application/zlib`, which have none: `zst`, `ac3`, `awb`, `hdr`, `z`, `a`, `lz4`, `lz`, `sz`, `qoi`, `exr`, `asf`, `flac` and `deb` are new.
- ISO base media files: the `hevc` and `hevx` brands are `image/heic-sequence` (was `image/heic`), `mif1` is `image/heif`, `msf1` is `image/heif-sequence`, the 3GPP brands are `video/3gpp` and `video/3gpp2`, and `NDAS`, `F4A ` and `F4B ` are `audio/mp4`. All of these used to fall through to `video/mp4`.
- `accept.negotiate` matches media range parameters (RFC 9110 section 12.5.1): `text/html;level=1` matches only offers with `level=1` and takes precedence over `text/html`, and `prefer` orders `text/plain;format=flowed` before `text/plain`. `charset` values are compared without regard to case.
- `accept.negotiate_value` matches a primary language subtag (2 to 8 letters) to a tag that starts with it and `-` (RFC 4647 basic filtering, so `en` matches `en-US`), with the longest matching range deciding. `identity` is acceptable unless `identity;q=0` or `*;q=0` rules it out, and an empty header picks `identity` when it is offered (RFC 9110 section 12.5.3).
- `accept.parse_values` puts the failing entry in `InvalidQValue`, as `parse` does, instead of the whole header, and `InvalidMediaRange` holds the whole entry instead of the range alone. A parameter that is not valid now fails the entry even after `q`, where it used to be skipped as an accept-ext.
- JSON nested more than 256 levels deep is not reported as JSON.

### Added

- `application/postscript` (`%!PS-Adobe-`) is detected.

### Fixed

- `accept.parse` and `accept.parse_values` reject a sign in the fraction of a q-value. `q=0.-1` used to give a quality of -0.01 and `q=0.+5` 0.05.
- `detect` no longer reports JSON for a JSON value followed by text, such as `[1] first item`.
- `detect` recognises `<b` as HTML, as WHATWG MIME Sniffing lists it, and HTML that starts with a comment (`<!-- -->` followed by an HTML tag). A comment followed by anything else, as in many Markdown files, stays text. Each HTML pattern needs a tag-terminating byte after it, so the two bytes `<a` are text. SVG that starts with a comment is SVG.
- `detect` no longer reports `application/zlib` for text starting with `x^`; a zlib header needs a binary data byte after it.
- `detect` no longer reports `image/bmp` for text starting with `BM`, `application/vnd.ms-cab-compressed` for text starting with `MSCF`, or `audio/mpeg` for text starting with `ID3`. The reserved fields of the BMP and CAB headers and the ID3v2 version byte are checked.
- `detect_charset` finds the XML `encoding` and the `<meta>` charset in documents that are not UTF-8, such as Shift_JIS or Latin-1, which is when the declaration matters. It used to give up when the first 1024 bytes were not valid UTF-8, including when the 1024th byte fell inside a UTF-8 character.
- `detect_charset` ignores an empty declared charset (it returned `Ok("")`) and a `charset=` outside a `<meta>` tag.
- `detect_charset` scans 3072 bytes, as `detect` reads, instead of 1024, and accepts a UTF-8 character that the limit cuts in two, also when the caller passes exactly the first 3072 bytes. Input with a binary data byte, such as UTF-16 without a byte order mark, gives `Error(Nil)` instead of `us-ascii`.

## [0.27.0] - 2026-11-23

### Changed

The public API is smaller: every lookup and detection function now returns a `Result`, and the lenient copy of each function is gone. `mimetype` goes from 33 functions to 22 and `mimetype/accept` from 12 to 5.

- `detect`, `detect_signature_only`, `detect_with_extension`, `detect_with_filename`, `extension_to_mime_type` and `filename_to_mime_type` return `Result(MimeType, Nil)`. They take the behaviour of the old `_strict` functions, which are removed. For the old fallback, use `result.unwrap(mimetype.octet_stream)`.
- `mime_type_to_extensions` still returns `List(String)`, `[]` for an unknown type. `mime_type_to_extensions_strict` is removed.
- `DetectionError`, `SimpleDetectionError` and `Reader` are removed. A failed lookup or detection is `Error(Nil)`; check `bytes == <<>>` to tell empty input apart.
- `detect_with_limit`, `detect_with_limit_strict`, `detect_signature_only_with_limit`, `detect_reader`, `detect_reader_strict` and `default_detection_limit` are removed. Detection always reads up to the first 3072 bytes. To detect from a reader, read the bytes and pass them to `detect`.
- Renamed: `essence_of` to `essence`, `parameter_of` to `parameter`, `charset_of_type` to `charset`, `charset_of` to `detect_charset`, and `default_mime_type` to `octet_stream`.
- `parameter`, `charset` and `detect_charset` return `Result(String, Nil)` instead of `Option(String)` or `Result(String, DetectionError(Nil))`.
- `accept.negotiate` and `accept.negotiate_value` return `Result(_, Nil)` instead of `Option(_)`, and their arguments are no longer labelled.
- `accept.parse_encoding`, `accept.parse_charset` and `accept.parse_language` are replaced by `accept.parse_values`.
- `accept.negotiate_strings`, `negotiate_encoding_strings`, `negotiate_charset_strings`, `negotiate_language_strings`, `NegotiateError` and `prefer_values` are removed. Parse the header and the offers, then call `negotiate`.
- The `q` field of `accept.AcceptItem` and `accept.ValueItem` is renamed `quality`.
- `accept.AcceptError` loses the `Malformed` variant, which no input produced, and the `InvalidQValue` that `parse` returns holds the entry without its surrounding whitespace.
- The supported-format list moved from the README to the "Supported formats" page on HexDocs.

multipartkit uses `filename_to_mime_type_strict`, `detect_strict` and `essence_of`, and needs updating for this release.

Before:

```gleam
case mimetype.detect_strict(bytes) {
  Ok(mime) -> mimetype.essence_of(mime)
  Error(mimetype.EmptyInput) -> "empty"
  Error(_) -> mimetype.to_string(mimetype.detect(bytes))
}
```

After:

```gleam
case bytes, mimetype.detect(bytes) {
  <<>>, _ -> "empty"
  _, Ok(mime) -> mimetype.essence(mime)
  _, Error(Nil) -> mimetype.to_string(mimetype.octet_stream)
}
```

## [0.26.0] - 2026-11-19

### Added

- GitHub Releases now attach the package tarball, `checksums.txt`, its cosign signature (`checksums.txt.sigstore.json`) and build provenance (`.intoto.jsonl`). See "Verifying releases" in the README.

### Fixed

- `charset_of` no longer reports `utf-8` for overlong 3- and 4-byte sequences, encoded UTF-16 surrogates (`ED A0 80` to `ED BF BF`) or code points above U+10FFFF; it returns `Error(NoMatch)` for them like for other invalid UTF-8.
- `accept.negotiate` and `accept.negotiate_strings` take an offer's q-value from the most specific matching media range, as RFC 9110 §12.5.1 requires. Before, the highest q among all matching ranges won, so `*/*, text/html;q=0` still selected text/html, and `text/*;q=0.3, */*;q=0.5` gave text/plain 0.5 instead of 0.3.

## [0.25.0] - 2026-09-10

### Changed

- The minimum Gleam version is now 1.14.0 (was 1.15.0). 1.14.0 builds and tests the package unchanged on both targets, and `gleam_stdlib` 1.0 already requires it. CI tests that floor alongside the latest Gleam 1.x.

## [0.24.0] - 2026-05-30

### Added

- `mimetype.parse_strict(input) -> Result(MimeType, ParseError)` — strict counterpart of `parse/1` that rejects the RFC 7231 §3.1.1.1 parameter-list violations the lenient parser silently drops: a trailing / bare / consecutive `;` (empty segment), a parameter with no `=value`, and an empty parameter name (`;=value`). These now return `Error(MalformedParameter(segment))`, naming the offending segment, instead of being thrown away — so callers validating a configuration value, a manifest field, or test fixtures can tell "no parameters" from "three malformed parameters we dropped". `parse/1` stays lenient by design (real-world HTTP `Content-Type` headers carry stray semicolons and whitespace) and is unchanged. A new `MalformedParameter(segment: String)` variant is added to `ParseError`. (#143)

## [0.23.0] - 2026-05-22

### Fixed

- `mimetype.extension_to_mime_type("mp4")` and `mimetype.filename_to_mime_type("*.mp4")` now return `video/mp4` instead of `application/mp4`, matching Python `mimetypes.guess_type`, jshttp/`mime-types`, every major browser's `Content-Type`, and the upstream `mime-db` consumer convention. `mp4` is listed under both `application/mp4` and `video/mp4` in `mime-db`, and the previous alphabetical tiebreak in the codegen picked the wrong primary type — `application/mp4` is a rare MPEG-4 metadata format, while `video/mp4` is what every web `.mp4` video actually carries. The codegen script (`scripts/generate_mime_db.sh`) now consults an explicit preference map for this kind of ambiguous extension before falling back to the source-priority + alphabetical tiebreak. `mp4v`, `mp4s`, `m4a`, and the other unambiguous mp4-family extensions are unaffected. The reverse table is unchanged (`application/mp4` still lists `mp4` in its extensions array, since both types do per `mime-db`). (#139)
- `mimetype.extension_to_mime_type("mkv")` and `mimetype.filename_to_mime_type("*.mkv")` now return `video/x-matroska` instead of `video/matroska`, matching the canonical type already documented in the README and CHANGELOG, the inverse lookup (`mime_type_to_extensions(video/x-matroska)` lists `mkv`, `mk3d`, `mks`), Python `mimetypes.guess_type`, Apache `mime.types`, nginx, and MDN. Both forms exist in the database; the forward lookup used to disagree with the inverse lookup because of the same alphabetical tiebreak fixed for `.mp4`. The preference map in `scripts/generate_mime_db.sh` is the single source of truth so the two tables stay aligned. (#140)

## [0.22.0] - 2026-05-20

### Changed

- `mimetype.parameter_of` and `mimetype.charset_of_type` now return `None` when the stored parameter value is the empty string (e.g. `text/plain; charset=`). RFC 9110 / RFC 7230 define `parameter-value` as `token / quoted-string`, both of which require at least one octet — `Some("")` would imply a value the grammar does not permit and breaks the implicit "`Some(_)` means meaningful content" contract that callers assume. `mimetype.parse` itself remains lenient: the empty-valued parameter is still stored and survives a `to_string` round-trip as the empty quoted-string `""`. (#126)
- `mimetype.is_a`, `mimetype.is_xml_based`, and `mimetype.ancestors` now recognise the RFC 6839 §3.1 structured-syntax suffix hierarchy. A type whose essence ends with `+xml` (e.g. `application/xhtml+xml`, `application/atom+xml`, `application/rss+xml`, `application/soap+xml`) is treated as a child of `application/xml`; `+json` types as children of `application/json`; `+zip` as `application/zip`; `+cbor` as `application/cbor`. The static hierarchy table still wins on collisions, so `image/svg+xml` continues to point at `text/xml`. Previously only types that had an explicit entry in the table (essentially just `image/svg+xml`) were recognised as XML-based, so every other `*+xml` type returned `False` from `is_xml_based` and `is_a(_, application/xml)`. (#128, #130)
- `mimetype.is_text` now returns `True` for `application/json`, `application/xml`, `application/javascript`, `application/ecmascript`, `application/sql`, `application/x-sql`, and every RFC 6839 §3.1 `*+json` / `*+xml` structured-syntax-suffix type, in addition to the `text/*` family. RFC 8259 §8.1 mandates that JSON be UTF-8 / UTF-16 / UTF-32 encoded, and browsers / HTTP intermediaries / log viewers / editors all treat JSON and XML as text — the previous strictly-`text/*` predicate forced every caller to write its own "is this safe to decode as a string?" override. Callers that want the old strictly-`text/*` semantics can use `string.starts_with(mimetype.essence_of(mt), "text/")` directly. (#129)
- `mimetype.mime_type_to_extensions(audio/mp3)` and `mimetype.mime_type_to_extensions_strict(audio/mp3)` now return the same six extensions (`mpga`, `mp2`, `mp2a`, `mp3`, `m2a`, `m3a`) as `audio/mpeg` instead of the truncated `["mp3"]` list. `audio/mp3` is widely used in browsers and HTML5 audio but is not IANA-registered; the canonical name for the same payload is `audio/mpeg`. An internal alias table in `mimetype/internal/lookup` canonicalises the spelling before the FFI lookup, so the choice of MIME string no longer silently reduces the extension set. (#131)

### Added

- `mimetype/accept.negotiate_strings`, `accept.negotiate_encoding_strings`, `accept.negotiate_charset_strings`, and `accept.negotiate_language_strings` — convenience wrappers that take the client header and the server offers as raw strings, returning the selected offer **verbatim** from the supplied list. The new `accept.NegotiateError` type distinguishes `InvalidHeader(reason: AcceptError)` (route to `400 Bad Request`), `InvalidOffer(raw: String)` (server-configuration bug → `500`), and `NoOverlap` (`406 Not Acceptable`). The previous three-step ceremony (`accept.parse` → `mimetype.parse` × n → `negotiate` → render) collapses into a single call for the HTTP server case where both sides arrive as strings. (#125)

### Fixed

- `mimetype.detect_with_extension` and `mimetype.detect_with_filename` no longer let a binary-claiming extension override text-shaped byte content. Previously, plain ASCII bytes with a `.png` extension returned `image/png` because the extension was consulted before the printable-ASCII heuristic; the same shape was the foundation of a security risk in upload pipelines where the extension is attacker-controlled (an image renderer / validator would process a text payload as if it were an image). Now: genuine byte signatures still win first; the extension is then reconciled with the byte-level text heuristic so that a text-treatable extension (e.g. `.csv`) keeps overriding the heuristic for specificity, but a binary-claiming extension (`.png`, `.zip`, `.jpg`) loses to bytes-as-text. JSON / XML / structural-sniff signatures are unaffected — they were already detected before the extension was consulted. (#127)

## [0.21.0] - 2026-05-16

### Added

- `mimetype.SimpleDetectionError`: type alias for `DetectionError(Nil)`, recommended at every non-reader call site so caller signatures no longer have to spell out the structurally unreachable `Nil` parameter. All non-reader functions in the public surface (`charset_of`, `detect_strict`, `detect_strict_with_limit`, the `extension_to_mime_type_strict` / `filename_to_mime_type_strict` families, and the combined `detect_*_strict` helpers) now declare their return type with the alias — the underlying type is unchanged, so existing callers that wrote `DetectionError(Nil)` keep compiling without modification. Reader callers continue to use `DetectionError(read_error)` directly. (#122)

## [0.20.0] - 2026-05-12

### Changed

- **BREAKING**: `mimetype.parse` now rejects parameter names that are
  not a valid RFC 9110 §5.6.6 / RFC 7230 §3.2.6 `token`. Inputs such
  as `"application/json; chars et=utf-8"`,
  `"application/json; cha\\trset=utf-8"`, or
  `"application/json; ch a r set=utf-8"` previously parsed to
  `Ok(_)` with the malformed name round-tripping through
  `to_string`, which would emit a `Content-Type` header that
  RFC-strict receivers drop the parameter from. They now return
  `Error(InvalidParameterName(name))`, carrying the trimmed but
  non-case-folded offending name. A new
  `InvalidParameterName(name: String)` variant is added to
  `ParseError`; existing exhaustive `case` clauses on `ParseError`
  must add a branch (or rely on the new variant being unreachable
  for the inputs they actually pass through). Same RFC-strict
  posture as #88's `valid_essence` fix, now extended to the
  parameter-name path. (#119)

## [0.19.0] - 2026-05-11

### Added

- `mimetype/accept` — RFC 9110 §12.5 content negotiation
  parser and selector. Handles `Accept`, `Accept-Encoding`,
  `Accept-Charset`, and `Accept-Language` headers (q-values,
  wildcards `*/*` and `type/*`, accept-ext parameters,
  whitespace tolerance per §5.6.3), and implements the §12.5.1
  proactive-negotiation algorithm via `negotiate/2`. (#116)

## [0.18.0] - 2026-05-11

### Added

- **Extension override layer**: a new `scripts/extension_overrides.json`
  file is merged into the upstream jshttp/mime-db output by
  `scripts/generate_mime_db.sh`. The merge is right-biased — entries
  in the overrides file take precedence over upstream entries with
  the same MIME-type key. This is the sustainable mechanism for
  adding extension mappings that upstream lacks (typical for IANA
  MIMEs whose canonical extension is documented elsewhere, and for
  community-standard MIMEs not in the IANA registry). Future
  extension gaps can be closed by adding a one-line override entry
  and running `just generate-db`. (#112)
- **`extension_to_mime_type("jsonl")`** now returns
  `application/jsonl` (community-standard for JSON Lines, used by
  Vector, Loki, jq, and most ML-dataset tooling). Closes #111.
- **`extension_to_mime_type("ndjson")`** now returns
  `application/x-ndjson` (de-facto MIME for newline-delimited JSON).
  (#112)

## [0.17.0] - 2026-05-09

### Fixed

- **detect**: RTF documents (`{\rtf1...`) were misdetected as
  `text/plain` because every byte in the header is printable ASCII
  and the magic-byte detector had no rule for them, so the input
  slid through to the `looks_like_plain_text` heuristic. Add a
  6-byte signature check (`{\rtf` + ASCII digit) that resolves to
  `application/rtf`. Closes the security gap where a Word-import
  endpoint with an `application/rtf`-only allowlist would silently
  reject valid RTF uploads, and the inverse case where a
  `text/plain`-permissive endpoint would accept an RTF file with
  embedded objects/macros. (#106, #107)

### Added

- Property-based and metamorphic tests using
  [metamon](https://github.com/nao1215/metamon) covering the public
  surface of the top-level `mimetype` module. Lives in
  `test/mimetype_metamon_test.gleam`. Highlights:
  `parse |> to_string` round-trips up to case (essence is normalised
  to lowercase per RFC 6838); `parse("")` and whitespace-only inputs
  are rejected with `EmptyMimeType`; alpha-only inputs without a
  slash are rejected; `is_image` / `is_text` agree with the
  `image/` / `text/` essence prefixes; `is_a` is reflexive on
  parsed types; extension lookup is case-insensitive and strips a
  leading `.`; `extension_to_mime_type_strict` round-trips through
  `mime_type_to_extensions_strict` for canonical extensions;
  unknown extensions return `application/octet-stream`;
  `detect(<<>>)` returns the octet-stream sentinel and
  `detect_strict(<<>>)` returns `Error(EmptyInput)`; PNG / JPEG /
  PDF / ZIP magic-byte signatures detect correctly; `detect` is
  stable when arbitrary trailing bytes are appended to a known
  signature (a `forall` over `bit_array`).

## [0.16.0] - 2026-05-07

### Documentation

- **mimetype** (public module): drop the "facade" paragraph from the
  top-level `////` doc that leaked the internal layout (referencing
  `mimetype/internal/*` and "reviewer ergonomics") into the published
  docs. The split between public surface and internal helpers is an
  implementation detail and shouldn't show up on hexdocs. (#103)

## [0.15.0] - 2026-05-07

### Fixed

- **Security:** `mimetype.parse` now rejects parameter values that
  contain ASCII control bytes (0x00-0x1F except HTAB `0x09`, plus
  DEL `0x7F`). Those bytes are valid in neither `token` nor
  `quoted-string` per RFC 7231 §3.1.1.1, and emitting them on the
  wire produces a malformed `Content-Type` header that downstream
  HTTP middleware refuses (a CRLF inside a quoted parameter value
  would otherwise smuggle a forged header). The new error variant
  `ParseError.InvalidParameterValue(parameter, byte)` names the
  offending parameter and codepoint so callers can render an
  actionable diagnostic. HTAB inside a quoted-string is still
  preserved verbatim (RFC-permitted). Same audit lens as
  ssevents#67 (CR/LF in data) and oaspec#546 (CR/LF in default
  HTTP headers); the parameter-value path was the missing
  companion. (#100)

## [0.14.0] - 2026-05-07

### Changed
- **internal**: `src/mimetype.gleam` is now a thin facade. The
  per-domain logic that previously lived in the same 870-line file —
  RFC 7230 / RFC 6838 wire-format parsing and serialisation,
  extension / filename lookup, family predicates and ancestor
  chains, and byte-signature detection — has moved to dedicated
  modules under `src/mimetype/internal/`: `parse.gleam`,
  `lookup.gleam`, `predicates.gleam`, and `detect.gleam`. The facade
  retains the `MimeType` opaque type, the public error types
  (`ParseError`, `DetectionError`, `Reader`), and a one-line wrapper
  for every `pub fn`. **No public API change** — every `mimetype.foo`
  call resolves identically. Internal-module imports are not part of
  the public contract; the existing `internal_modules` declaration
  in `gleam.toml` already documents that. CONTRIBUTING.md is
  extended with a "where to put new detection rules / new parser
  logic" section. (#95)

### Documentation
- `mimetype.parameter_of` docstring now pins three previously
  under-documented behaviours that callers had to discover by
  experiment: (a) when an input string carries the same parameter
  name twice, the first occurrence wins; (b) lookup keys are
  matched case-insensitively because both the lookup key and the
  stored names are lowercased at construction time; (c) whitespace
  *around* a token value is stripped, but whitespace *inside* a
  quoted-string is preserved verbatim. Four matching regression
  tests in `test/mimetype_test.gleam` lock the behaviour against
  silent regressions, and the README cross-links the docstring as
  the authoritative reference for parameter semantics. (#94)

### Fixed
- `mimetype.to_string` is now round-trippable through `parse/1` for
  every parameter value. Previously, values that contained a
  token-illegal character (whitespace, `;`, `,`, `"`, `\`, `=`, etc.)
  were emitted unquoted, so a value like `"a;b"` came out as
  `payload=a;b` and the next `parse/1` split at the literal `;`,
  losing `";b"`. The serialiser now applies RFC 7230 §3.2.6
  quoted-string rules: token-valid values pass through unchanged
  (e.g. `charset=utf-8`), and anything else — including the empty
  string — is wrapped in `"..."` with inner `"` and `\`
  backslash-escaped. This is the symmetric counterpart of the
  existing `unquote_value` parser path, so the round-trip property
  documented in `to_string`'s docstring now actually holds. (#93)

## [0.13.0] - 2026-05-06

### Fixed
- `mimetype.parse/1` is now quoted-string-aware when splitting
  parameters: a `;` (or `=`) inside a `"..."` value is preserved as
  part of the value instead of being treated as a parameter separator.
  Previously, `parse("application/json; description=\"a; b\"; charset=utf-8")`
  truncated `description` to `"a` and parsed the rest of the
  quoted-string as further top-level parameters, violating
  RFC 7230 §3.2.6 which permits `;` inside `qdtext`. The new splitter
  is also `\\`-escape aware so values like `"a\"b; c"` round-trip.
  This is a strict superset of the unquoting fix in #69. (#89)
- `mimetype.parse/1` now rejects `Content-Type` strings whose
  `type/subtype` essence contains internal whitespace, control
  characters, or any other non-`tchar` byte. The previous
  implementation only checked that both halves were non-empty, so
  inputs like `"text/ html"`, `"text /html"`, and `"text/ht\tml"`
  silently produced `Ok(...)` even though RFC 6838 / RFC 7231 §3.1.1.1
  require both halves to be `token`s (`1*tchar` per RFC 7230 §3.2.6).
  These inputs now return `Error(InvalidMimeType(input))`. Valid
  token essences with the printable-ASCII tchar specials
  (`!#$%&'*+-.^_\`|~`) — e.g. `application/vnd.api+json` — still
  parse successfully. (#88)

## [0.12.0] - 2026-05-04

### Documentation

- **readme**: Lead with the two highest-traffic uses — picking a
  `Content-Type` for file serving, and validating uploads against magic
  bytes — before the API reference and the boundary discussion. The
  capability and limitation notes that previously sat between the
  install snippet and the first example were preserved verbatim and
  moved into a new "Capabilities and limitations" section after the
  happy path. (#85)

### Changed

- **internal**: `mimetype/internal/magic` lifts the printable-ASCII
  `text/plain` fallback out of the `signatures` const so
  `detect_signature/1` no longer has to filter it out on every call.
  `detect/1` falls through to the fallback explicitly when no other
  signature matches; observable behavior is unchanged. (#85)

## [0.11.0] - 2026-04-30

### Added

- **bench**: new local benchmark harness under
  `test/mimetype_bench.gleam` covering the hot lookup and detection
  paths — extension lookup, reverse MIME lookup, filename lookup,
  fixed-signature detection (PNG / PDF / ZIP), structural ZIP-container
  detection (DOCX / JAR), structural sniffs (JSON / HTML), and the
  printable-ASCII fallback. Each case prints a Markdown row of `ns/op`
  figures after a one-pass warmup. Two new justfile recipes —
  `just bench-erlang` and `just bench-javascript` (and `just bench`
  for both) — drive the harness on each target. A monotonic-time FFI
  helper for each runtime sits next to the bench module in `test/`.
  The harness is intentionally not wired into PR-time CI gates; it is
  for local A/B comparison and ad-hoc investigation. (#77)

### Changed

- **README**: the "Supported magic-number formats" bullet list is now
  generated from the signature table in
  `src/mimetype/internal/magic.gleam` by
  `scripts/generate_supported_formats.sh`. The new `just generate-readme`
  recipe rewrites the section in place; `just readme-check` (and a
  dedicated `readme-up-to-date` CI job) fails when the committed README
  drifts from the implementation. The previous hand-curated list missed
  several signatures already in the source (`application/json`,
  `application/msword`, `image/svg+xml`, the `font/*` family, etc.); the
  generated list surfaces the full set, grouped by top-level family
  (Application / Audio / Font / Image / Text / Video). (#76)

### Documentation

- **README**: new "Reader-based detection" section between Usage and
  Supported formats. It documents the synchronous `Reader` contract,
  shows an in-memory adapter snippet, sketches a BEAM file-prefix
  adapter pattern, and explains why browser `File` / `Blob` /
  `ReadableStream` sources should be awaited up-front and passed to
  `detect` rather than wrapped in a fake-async reader. A trailing
  subsection enumerates the four `DetectionError` constructors —
  `EmptyInput`, `NoMatch`, `ReaderError(e)`, `UnknownExtension(_)` —
  so users adopting `detect_reader_strict` can distinguish reader IO
  failure from a genuine no-signature outcome without reverse-engineering
  the type. (#75)

### Tests

- **cross-target**: twelve new tests under a "Issue #73" header in
  `test/mimetype_test.gleam`, covering `detect_reader` parity with
  `detect(bytes)` for JPEG / DOCX / JSON / HTML payloads,
  `detect_reader_strict` edge cases for empty and partial reader
  payloads, ZIP-allowlist negatives (a stored-`mimetype` entry with
  junk content and a ZIP with only `[Content_Types].xml` must fall
  back to `application/zip`), and `detect_with_filename` /
  `detect_with_extension` precedence around empty bytes plus known
  or unknown hints — including the `EmptyInput` contract for the
  strict variants and basename extraction for path-form filenames.
  All tests run on both Erlang and JavaScript automatically. (#73)

## [0.10.0] - 2026-04-30

### Added

- **automation**: scheduled `Refresh mime-db` workflow
  (`.github/workflows/refresh-mime-db.yml`) runs weekly and on
  `workflow_dispatch`. When upstream `jshttp/mime-db` has moved past
  the pinned commit, the workflow regenerates the embedded data
  tables in a fresh checkout, detects whether the output differs
  from `main`, and files (or updates) an
  `automation:mime-db-refresh`-labelled issue summarising the
  upstream version, commit, and `git diff --stat` of the regenerated
  files. The workflow does not push or open a PR — a maintainer
  consumes the issue, runs the documented regeneration steps
  locally, and opens a normal review PR. CONTRIBUTING.md is
  extended with an "Automated upstream drift detection" section
  documenting the workflow and the manual override path. (#72)

## [0.9.0] - 2026-04-29

### Fixed

- **`parse`** now strips the surrounding `"` delimiters from quoted-string
  parameter values per RFC 7230 §3.2.6, and decodes backslash escapes
  inside (`\X` → `X`). `parameter_of(parse("text/html; charset=\"utf-8\""), "charset")`
  now returns `Some("utf-8")` instead of `Some("\"utf-8\"")`. The same
  fix unwraps quoted boundaries (`boundary="foo\"bar"` decodes to `foo"bar`)
  and stabilises round-tripping through `to_string` + `parse`. Token-form
  values pass through unchanged. Malformed inputs (lone `"`, unmatched
  leading `"`, trailing lone `\`) are passed through unchanged so the
  parser stays tolerant of off-spec wire input. (#69)

## [0.8.0] - 2026-04-29

### Added

- Detect OpenDocument ZIP containers via their required leading
  `mimetype` entry: `application/vnd.oasis.opendocument.text`
  (`.odt`), `application/vnd.oasis.opendocument.spreadsheet`
  (`.ods`), and `application/vnd.oasis.opendocument.presentation`
  (`.odp`). This brings content-based detection into line with the
  existing extension database and ZIP subtype hierarchy.
- **`pub opaque type MimeType`**: a normalised, validated MIME type
  value carrying both the essence (`type/subtype`) and the parsed
  parameter list. All detection / lookup helpers now return
  `MimeType` (or `Result(MimeType, _)`); predicates and accessors
  operate on `MimeType` rather than ad-hoc strings. Construction:
    - `parse(String) -> Result(MimeType, ParseError)` — wire-format
      parser. Returns `Error(EmptyMimeType)` for empty input and
      `Error(InvalidMimeType(original))` for malformed essences.
    - `to_string(MimeType) -> String` — serialise back to the
      wire format (round-trippable through `parse`).
  Accessors:
    - `essence_of(MimeType) -> String`
    - `parameter_of(MimeType, String) -> Option(String)`
    - `charset_of_type(MimeType) -> Option(String)`
- **`ParseError`** type, with `EmptyMimeType` and
  `InvalidMimeType(String)` variants, returned by `parse/1`.

### Changed

- **API-wide `String` → `MimeType` (BREAKING)**: every detection
  and lookup function now returns `MimeType` (or
  `Result(MimeType, DetectionError(_))`) instead of a bare
  `String`. Predicates and ancestor helpers take `MimeType`.
  Affected functions:
    - `detect`, `detect_strict`
    - `detect_with_limit`, `detect_with_limit_strict`
    - `detect_signature_only`, `detect_signature_only_with_limit`
    - `detect_with_extension`, `detect_with_extension_strict`
    - `detect_with_filename`, `detect_with_filename_strict`
    - `detect_reader`, `detect_reader_strict`
    - `extension_to_mime_type`, `extension_to_mime_type_strict`
    - `filename_to_mime_type`, `filename_to_mime_type_strict`
    - `mime_type_to_extensions`, `mime_type_to_extensions_strict`
      (argument changes from `String` to `MimeType`; return list
      stays `List(String)`)
    - `is_image`, `is_text`, `is_audio`, `is_video`
    - `is_a` (both arguments), `is_zip_based`, `is_xml_based`
    - `ancestors` (argument and list element type both `MimeType`)
  `default_mime_type` is now a `MimeType` constant rather than a
  `String`. Migration:
    - Reading: pipe results through `to_string` (for the wire
      form) or `essence_of` (for `type/subtype`). Predicates
      compose directly on the new value, no extraction needed.
    - Constructing arguments: replace bare strings with
      `parse(s)` (and `result.unwrap` / `let assert` if you
      know the input is well-formed). For
      `mime_type_to_extensions`, that's the most common
      migration site.
  `charset_of(BitArray)` continues to return
  `Result(String, DetectionError(Nil))` — its result is a charset
  name, not a MIME type. Closes #62. (#62)
- **Strict family (BREAKING)**: the ten strict-family functions
  (`detect_strict`, `detect_with_limit_strict`,
  `detect_signature_only`, `detect_signature_only_with_limit`,
  `detect_with_extension_strict`, `detect_with_filename_strict`,
  `extension_to_mime_type_strict`, `filename_to_mime_type_strict`,
  `charset_of`) now return `Result(_, DetectionError(Nil))` instead
  of `Result(_, Nil)`, matching the shape `detect_reader_strict`
  already used in 0.7.0. `DetectionError` gains two new variants
  alongside the existing `NoMatch` and `ReaderError(_)`:
    - `EmptyInput` — the input was a zero-byte `BitArray`, an empty
      extension string, or a path with no usable extension.
    - `UnknownExtension(String)` — the supplied filename / extension
      is not in the MIME database; the normalised lookup key is
      carried so callers can render it without re-parsing.
  Migration: callers that pattern-matched `Error(Nil)` switch to
  matching the relevant variant (often `Error(NoMatch)` for
  detection failures, `Error(EmptyInput)` for empty inputs, and
  `Error(UnknownExtension(_))` for the extension-lookup failures of
  `extension_to_mime_type_strict` / `filename_to_mime_type_strict`).
  Closes the rest of #61. (#61)
- **`charset_of` (BREAKING, behaviour change)**: now returns
  `Error(EmptyInput)` for the zero-byte `BitArray`. Previously the
  internal pure-ASCII fallback caused `charset_of(<<>>)` to return
  `Ok("us-ascii")`, which was surprising — "no bytes" is not
  evidence of an encoding. Non-empty inputs whose encoding cannot
  be determined now return `Error(NoMatch)` (renamed from
  `Error(Nil)`).

### Removed

- **`essence(String) -> String` (BREAKING)** — replaced by
  `essence_of(MimeType) -> String`. Migration: parse the string
  first via `parse/1`, then call `essence_of` on the result.
- **`parameter(String, String) -> Result(String, _)` (BREAKING)** —
  replaced by `parameter_of(MimeType, String) -> Option(String)`.
  The error shape collapses from `DetectionError` to `Option`
  because `parse/1` now front-loads the validation.
- **`charset(String) -> Result(String, _)` (BREAKING)** — replaced
  by `charset_of_type(MimeType) -> Option(String)`. Same migration
  as `parameter`.

### Documentation

- README now describes the actual shallow ZIP-container inspection
  behavior. The previous wording incorrectly implied that ZIP-based
  Office-family formats were not distinguished at all.
- README's `detect_strict(<<>>)` example shows the new
  `Error(EmptyInput)` shape.
- README usage block rewritten to show the `MimeType` workflow:
  `to_string` for serialisation, `parse` for construction,
  `essence_of` / `is_image` / `charset_of_type` for inspection.

## [0.7.0] - 2026-04-28

### Changed

- **Reader (BREAKING)**: `Reader = fn(Int) -> Result(BitArray, String)`
  is now `Reader(read_error) = fn(Int) -> Result(BitArray, read_error)`.
  Generic `read_error` lets JS-side readers (FileReader,
  ReadableStream) and BEAM-side readers (file handles, HTTP clients)
  preserve their richer error shapes through `detect_reader_strict`
  instead of being collapsed to a stringly-typed placeholder.
- **detect_reader_strict (BREAKING)**: returns
  `Result(String, DetectionError(read_error))` instead of
  `Result(String, Nil)`. The new `DetectionError(e)` type has two
  variants: `NoMatch` (the reader produced bytes but no signature
  matched) and `ReaderError(e)` (the reader itself failed before
  any bytes could be inspected, carrying the reader's own error
  through unchanged). Callers can now distinguish a
  format-recognition failure from an upstream read failure — useful
  for HTTP upload pipelines that want to render "couldn't read the
  file" differently from "we don't recognise this format".
  Migration: the lenient `detect_reader/2` shape is unchanged
  (still returns `String`); call sites that previously matched
  `Error(Nil)` against `detect_reader_strict` switch to matching
  `Error(NoMatch)` or `Error(ReaderError(_))`. (#61, partial)

### Notes

- This is a partial fix toward #61: only the `Reader`-bearing path
  carries the new structured error. The other `*_strict` functions
  in the strict family (`extension_to_mime_type_strict`,
  `filename_to_mime_type_strict`, `detect_strict`,
  `detect_with_limit_strict`, `detect_signature_only`,
  `detect_with_extension_strict`, `detect_with_filename_strict`,
  `parameter`, `charset`, `charset_of`) still return
  `Result(_, Nil)`. Migrating those to a unified
  `DetectionError(_)` shape is its own follow-up because each one
  has a different "no useful answer" reason
  (`UnknownExtension(_)`, `EmptyInput`, …) that needs a separate
  modelling pass.

## [0.6.0] - 2026-04-28

### Fixed

- `detect_with_filename/2` and `detect_with_extension/2` now consult
  the filename / extension hint when the byte signature side only
  matched the printable-ASCII fallback. Previously the
  printable-ASCII heuristic was treated as a "match", so a `.csv`
  filename paired with CSV content returned `text/plain` and the
  filename hint was silently ignored — defeating the canonical use
  case ("I have an upload, here's a `.csv` filename hint, give me
  a sensible Content-Type"). Genuine binary or structural signatures
  (PNG, JPEG, ZIP, JSON / HTML / XML / SVG, BOM-tagged text, ...)
  still take priority over the filename hint. The printable-ASCII
  heuristic remains the last-resort fallback when neither the byte
  signature nor the filename's extension is recognisable. (#58)

### Added

- `detect_signature_only/1` and `detect_signature_only_with_limit/2`
  expose the "genuine signature only" detection path: real magic
  numbers and structural sniffs return `Ok(mime_type)`, plain-ASCII
  payloads return `Error(Nil)`. This is the building block behind
  the `detect_with_filename` / `detect_with_extension` fix above and
  is useful for callers that want to compose their own fallback
  shape against a stronger out-of-band hint. (#58)

## [0.5.0] - 2026-04-28

### Documentation

- `detect/1` and `detect_strict/1` docstrings now spell out the
  fallback contract: `detect/1` returns `"application/octet-stream"`
  (the value of `default_mime_type`) for any input with no recognisable
  magic bytes, including the empty `BitArray`, while `detect_strict/1`
  returns `Error(Nil)` for the same case so callers can tell "no
  signature found" from "signature found". The README's `detect`
  example block also shows the empty-input + `detect_strict/1` pair so
  the choice between the two surfaces near the first usage line. (#54)
- README correctly describes what the library does and does not sniff.
  The previous wording claimed `mimetype` "does not detect text encodings
  or sniff `text/plain` heuristically" and "does not currently expose
  dedicated charset or MIME-parameter parsing helpers" — both contradicted
  the printable-ASCII heuristic added in #20 and the four UTF-BOM
  signatures (which surface `text/plain; charset=utf-*`). The relevant
  bullets now describe the actual behaviour: bare `text/plain` for
  printable-ASCII payloads, `text/plain; charset=<utf-X>` for the four
  BOM signatures, and no other MIME-parameter parsing or text-encoding
  detection. (#53)

## [0.4.0] - 2026-04-27

### Changed

- Cache the Erlang FFI MIME-DB lookup tables via `persistent_term`. The
  previous implementation rebuilt the full ~900-entry `extension_to_mime_table`
  and `mime_type_to_extensions_table` maps on every call to
  `extension_to_mime_type/1` or `mime_type_to_extensions/1`, allocating fresh
  maps per invocation and adding GC pressure on hot paths (e.g.
  Content-Type detection per HTTP request). The tables are now built lazily on
  first access and reused for the lifetime of the VM. The JavaScript target
  was already module-level cached and is unchanged. (#48)

### Fixed

- Recognize MP4 files using ISO BMFF brands beyond the previously enumerated
  set (`isom`, `iso2`, `mp41`, `mp42`, `avc1`). Any input with `ftyp` at offset
  4 and a full 4-byte brand at offset 8 is now classified as `video/mp4`,
  unless a more specific signature matches first (`avif`/`avis` → `image/avif`,
  `heic`/`heix`/`hevc` → `image/heic`, `` M4A  ``/`` M4B  ``/`` M4P  `` →
  `audio/mp4`, `` qt   `` → `video/quicktime`). Brands such as `` M4V  ``,
  `` f4v  ``, `MSNV`, `NDAS`, `dash`, and `mp71` are no longer reported as
  `application/octet-stream`.
  (#49)

## [0.3.0] - 2026-04-27

### Added

- Add `Reader` type and `detect_reader`/`detect_reader_strict` functions for
  streaming MIME detection without loading entire files into memory. The reader
  callback is called once with the byte limit and the result is fed through
  the existing magic pipeline. (#27)
- Detect pre-2007 Microsoft Office binary formats via OLE Compound File Binary
  (CFB) header and UTF-16LE stream name scanning: `.doc` → `application/msword`,
  `.xls` → `application/vnd.ms-excel`, `.ppt` → `application/vnd.ms-powerpoint`.
  Unrecognized CFB files fall back to `application/x-ole-storage`. (#21)
- Detect ZIP-based container formats by inspecting local file header entry
  filenames: EPUB (`application/epub+zip`), DOCX/XLSX/PPTX (Office Open XML),
  JAR (`application/java-archive`), and APK
  (`application/vnd.android.package-archive`). Generic ZIP archives continue
  to return `application/zip`. (#16)

## [0.2.0] - 2026-04-26

- Detect `application/json` from leading bytes via a bounded JSON-prefix
  validator. Top-level objects (`{...}`) and arrays (`[...]`) are recognized
  after optional UTF-8 BOM and whitespace, including truncated inputs.
  Bare top-level scalars (numbers, strings, `true`/`false`/`null`) are
  intentionally not sniffed to avoid false positives on plain text. (#19)
- Detect `text/html` from leading bytes by case-insensitive matching on a
  WHATWG-aligned tag list (`<!doctype html`, `<html`, `<head`, `<body`,
  `<script`, `<iframe`, `<table`, `<style`, `<title`, `<br`, `<p`, `<h1`,
  `<div`, `<font`, `<img`, `<a`) followed by a tag-terminating byte
  (whitespace, `>`, or end of input). (#17)
- Detect `text/xml` from leading bytes by recognizing the lowercase
  `<?xml` declaration followed by a tag-terminating byte. Both detectors
  strip an optional UTF-8 BOM and HTML whitespace before matching. (#17)
- Detect `image/svg+xml` from the XML root element. The detector skips an
  optional UTF-8 BOM, whitespace, an `<?xml ... ?>` prolog, an
  `<!DOCTYPE ...>` declaration, and any number of `<!-- ... -->` comments
  before checking for a case-sensitive `<svg` element followed by a tag
  terminator (whitespace, `>`, `/`, or end of input). Takes priority over
  the generic `text/xml` signature so that SVG payloads with an XML
  prolog are reported as `image/svg+xml`. (#18)
- Detect six font formats from leading-byte signatures: TrueType (`font/ttf`),
  OpenType (`font/otf`), TrueType Collection (`font/collection`), WOFF
  (`font/woff`), WOFF2 (`font/woff2`), and Embedded OpenType
  (`application/vnd.ms-fontobject`). MIME types follow RFC 8081. (#22)
- Detect nine additional image formats from leading-byte signatures:
  Photoshop (`image/vnd.adobe.photoshop`), JPEG 2000 (`image/jp2`),
  JPEG XL raw codestream and ISO BMFF container (both `image/jxl`),
  DirectDraw Surface (`image/vnd.ms-dds`), Radiance HDR
  (`image/vnd.radiance`), OpenEXR (`image/x-exr`), QOI (`image/x-qoi`),
  and FITS (`image/fits`). Targa (TGA) is intentionally excluded
  because its only reliable magic is at end-of-file. (#23)
- Detect eight additional compression / archive formats: LZ4 frame and
  legacy (`application/x-lz4`), lzip (`application/x-lzip`), Snappy
  framed (`application/x-snappy-framed`), `.Z` compress
  (`application/x-compress`), ar archive (`application/x-archive`),
  LZH/LHA (`application/x-lzh-compressed`), and zlib raw streams
  (`application/x-deflate`). The zlib detector is intentionally placed
  last so it only fires when no other signature matched, since its
  2-byte magic is heuristic and false-positive prone. Brotli is
  intentionally excluded because the format has no fixed magic. (#24)
- Detect additional audio/video formats: ASF / WMV / WMA
  (`application/vnd.ms-asf`), Flash Video (`video/x-flv`), AAC ADTS and
  AAC ADIF (both `audio/aac`), AMR (`audio/amr`), AMR-WB
  (`audio/amr-wb`), and AC3 (`audio/ac3`). Differentiate Matroska
  (`video/x-matroska`) from WebM (`video/webm`) by inspecting the EBML
  DocType element within the first 256 bytes — a regression from the
  previous behavior where any EBML magic was reported as WebM. (#25)
- Add `charset_of(bytes) -> Result(String, Nil)` for character encoding
  detection of text payloads. Composes four signals in priority order:
  Unicode BOM, XML prolog `encoding="..."`, HTML
  `<meta charset="...">` (or `<meta http-equiv> content="; charset=..."`),
  and a UTF-8 validity scan. Returns `utf-8`, `us-ascii`, `utf-16le`,
  `utf-16be`, `utf-32le`, `utf-32be`, or whatever charset the in-document
  declaration specifies (e.g. `shift_jis`, `iso-8859-1`). Returns
  `Error(Nil)` for non-UTF-8 high-byte content with no declaration. (#29)
- Add a static MIME-type subtype tree and matching public predicates:
  `is_a(mime, parent)` (reflexive + transitive), `is_zip_based`,
  `is_xml_based`, and `ancestors`. Initial parent map covers OOXML
  (`docx`/`xlsx`/`pptx`), OpenDocument (`odt`/`ods`/`odp`), `epub`,
  `jar`, `apk` → `application/zip`; legacy MS Office (`doc`/`xls`/`ppt`)
  → `application/x-ole-storage`; and `image/svg+xml` → `text/xml`.
  Tree mirrors the design of Go's `gabriel-vasile/mimetype` (single
  parent per child). (#26)
- Add `detect_with_limit` and `detect_with_limit_strict` plus the
  `default_detection_limit = 3072` constant. Callers can now bound
  the number of leading bytes the detector inspects, matching the
  knob Go's `gabriel-vasile/mimetype` exposes via `SetLimit`. The
  existing `detect`/`detect_strict` continue to work and are now
  defined as `detect_with_limit(_, default_detection_limit)`. (#28)
- Detect plain text as a final fallback. Inputs prefixed with a
  Unicode BOM are reported with the explicit charset
  (`text/plain; charset=utf-8`, `…charset=utf-16le`,
  `…charset=utf-16be`, `…charset=utf-32le`, `…charset=utf-32be`).
  Inputs without a BOM that are entirely printable ASCII or HTML
  whitespace within the first 1 KB are reported as `text/plain`.
  Inputs containing C0 control bytes (other than tab/LF/FF/CR), 0x7F,
  or any byte ≥ 0x80 are treated as binary and continue to fall back
  to `application/octet-stream`. The check is registered as the final
  signature so binary formats and other text formats are detected
  first. **Behavior change**: inputs that previously fell through to
  `application/octet-stream` but consist entirely of printable ASCII
  (e.g. a config file, a CSV-without-extension, or a near-miss HTML
  fragment) are now reported as `text/plain`. (#20)

## [0.1.0] - 2026-04-26

- Added the initial cross-target Gleam project scaffold (`just`, `mise`, CI, release workflow).
- Added MIME type lookup derived from `mime-db`.
- Added common magic-number detection for binary file formats.

Until `1.0.0`, breaking changes may still occur in minor `0.x`
releases.
