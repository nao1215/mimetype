import { length as string_length } from "../../../gleam_stdlib/gleam/string.mjs";

// Offsets are in UTF-16 code units here and in bytes on Erlang.

export function size_of(text) {
  return text.length;
}

export function part(text, start, end) {
  return text.slice(start, end);
}

export function is_token(text) {
  return /^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$/.test(text);
}

// The whitespace that `string.trim` removes and the characters with a
// meaning in a header, the same ones as in `text.gleam`.
const specials = new Map(
  [..." \t\n\v\f\r\",;=\\\u0085\u200e\u200f\u2028\u2029"].map((character) => [
    character.charCodeAt(0),
    character,
  ]),
);

const ascii_specials = Array.from({ length: 128 }, (_, code) =>
  specials.get(code),
);

export function find(text, from) {
  for (let at = from; at < text.length; at++) {
    const code = text.charCodeAt(at);
    const character = code < 128 ? ascii_specials[code] : specials.get(code);
    if (character === undefined) continue;
    // The other whitespace characters are controls, which join nothing.
    if (code >= 0x20 && code < 128) {
      const start = joined_start(text, from, at);
      const end = joined_end(text, at + 1);
      if (end - start > 1) return [start, end, text.slice(start, end)];
    }
    return [at, at + 1, character];
  }
  return [text.length, text.length, ""];
}

// A few characters, such as U+0600, form one grapheme with the character
// after them.
function joined_start(text, from, at) {
  while (at > from && text.charCodeAt(at - 1) >= first_mark) {
    const is_pair = (text.charCodeAt(at - 1) & 0xfc00) === 0xdc00;
    const before = at - (is_pair ? 2 : 1);
    if (!(joins(text.codePointAt(before)) & joins_next)) break;
    at = before;
  }
  return at;
}

function joined_end(text, at) {
  while (text.charCodeAt(at) >= first_mark) {
    const code_point = text.codePointAt(at);
    if (!(joins(code_point) & joins_previous)) break;
    at += code_point > 0xffff ? 2 : 1;
  }
  return at;
}

// No character below the first combining mark joins another one, apart from
// CR LF.
const first_mark = 0x300;

const is_known = 1;
const joins_next = 2;
const joins_previous = 4;

// What is known about each code point up to U+FFFF.
let known;

function joins(code_point) {
  known ??= new Uint8Array(0x10000);
  if (known[code_point]) return known[code_point];
  const character = String.fromCodePoint(code_point);
  const result =
    is_known |
    (is_grapheme(character + ";") ? joins_next : 0) |
    (is_grapheme(";" + character) ? joins_previous : 0);
  if (code_point < known.length) known[code_point] = result;
  return result;
}

function is_grapheme(text) {
  return string_length(text) === 1;
}

export function trim(text) {
  let end = text.length;
  while (end > 0 && space_before(text, end)) end--;
  let start = 0;
  while (start < end && space_before(text, start + 1)) {
    if (joined_end(text, start + 1) > start + 1 && text[start] === " ") break;
    start++;
  }
  return text.slice(start, end);
}

// The size of the whitespace character that ends at `end`, or 0.
export function space_before(text, end) {
  switch (text.charCodeAt(end - 1)) {
    case 0x20:
    case 0x09:
    case 0x0a:
    case 0x0b:
    case 0x0c:
    case 0x0d:
    case 0x85:
    case 0x200e:
    case 0x200f:
    case 0x2028:
    case 0x2029:
      return 1;
    default:
      return 0;
  }
}
