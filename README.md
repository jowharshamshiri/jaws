# jaws

JSON (RFC 8259) for Rattle programs: strict reading into a document, and writing piece by piece.

```rattle
/// The host and port of {"host": "...", "port": 8080}. Without a port it is 80.
fn address(file: &[u8]) -> Result<(String, u64), jaws::JsonError> {
    let document = jaws::parse(file)?;
    let root = document.root();
    let host = root.get("host").and_then(|it| it.as_str()).unwrap_or("localhost");
    let port = root.get("port").and_then(|it| it.as_u64()).unwrap_or(80);
    Ok((String::from(host), port))
}

/// {"ok":true,"path":"..."}
fn answer(path: &str) -> Result<String, jaws::JsonError> {
    let mut out = jaws::Writer::new();
    out.begin_object();
    out.name("ok");
    out.bool(true);
    out.name("path");
    out.string(path);
    out.end_object();
    Ok(out.finish()?.into_string())
}
```

## Interface

```rattle
pub const MAX_DEPTH: usize = 128;

pub fn parse(text: &[u8]) -> Result<Document, JsonError>;
pub fn quote(text: &str) -> String;

#[derive(Clone, Copy, Debug)]
pub struct Options { /* private */ }

impl Options {
    pub fn new() -> Options;
    pub fn max_depth(self, depth: usize) -> Options;
    pub fn max_values(self, count: usize) -> Options;
    pub fn allow_repeated_names(self) -> Options;
    pub fn parse(self, text: &[u8]) -> Result<Document, JsonError>;
}

#[derive(Drop)]
pub struct Document { /* private */ }

impl Document {
    pub fn root(&self) -> Value<'_>;
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind { Null, Bool, Number, String, Array, Object }

#[derive(Clone, Copy)]
pub struct Value<'a> { /* private */ }

impl<'a> Value<'a> {
    pub fn kind(self) -> Kind;
    pub fn is_null(self) -> bool;
    pub fn as_bool(self) -> Option<bool>;
    pub fn as_str(self) -> Option<&'a str>;
    pub fn as_u64(self) -> Option<u64>;
    pub fn as_i64(self) -> Option<i64>;
    pub fn as_f64(self) -> Option<f64>;
    pub fn number_text(self) -> Option<&'a str>;
    pub fn text(self) -> &'a str;
    pub fn len(self) -> usize;
    pub fn get(self, name: &str) -> Option<Value<'a>>;
    pub fn elements(self) -> Elements<'a>;       // an Iterator of Value<'a>
    pub fn members(self) -> Members<'a>;         // an Iterator of (&'a str, Value<'a>)
}

#[derive(Drop)]
pub struct Writer { /* private */ }

impl Writer {
    pub fn new() -> Writer;
    pub fn indented(spaces: usize) -> Writer;
    pub fn begin_object(&mut self);
    pub fn end_object(&mut self);
    pub fn begin_array(&mut self);
    pub fn end_array(&mut self);
    pub fn name(&mut self, name: &str);
    pub fn string(&mut self, text: &str);
    pub fn u64(&mut self, value: u64);
    pub fn i64(&mut self, value: i64);
    pub fn f64(&mut self, value: f64);
    pub fn bool(&mut self, value: bool);
    pub fn null(&mut self);
    pub fn json(&mut self, value: &JsonText);
    pub fn value(&mut self, value: Value<'_>);
    pub fn finish(self) -> Result<JsonText, JsonError>;
}

#[derive(Clone, Debug, PartialEq, Eq, Drop)]
pub struct JsonText { /* private */ }

impl JsonText {
    pub fn check(text: &[u8]) -> Result<JsonText, JsonError>;
    pub fn as_str(&self) -> &str;
    pub fn into_string(self) -> String;
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct JsonError { /* private */ }           // Display and std::error::Error

impl JsonError {
    pub fn kind(self) -> JsonErrorKind;
    pub fn offset(self) -> usize;
}
```

## What each does

**Reading.** `parse` reads a text that is one JSON value, with whitespace around it or none, and refuses anything else.
`Options` sets the limits, and `allow_repeated_names` lets an object have several members of one name. The `Document`
owns all it needs, so the source can go. Its `Value`s borrow from it, and are free to copy.

- `as_…` gives the value only if it is of that kind. `as_u64` takes a number written with digits alone, and `as_i64` one
  with a minus sign too, if it fits: `1.0` and `1e2` are neither. `as_f64` gives the nearest double, or None if that is
  infinite. `number_text` is the number as it was written, whatever its size.
- `text` is any value as it was written, with the whitespace inside it.
- `len` is how many elements an array has, or members an object; 0 for other kinds.
- `get` finds a member by its name. If names repeat, it gives the last. `elements` and `members` go through an array or
  object in order, and are empty for other kinds.

**Writing.** A `Writer` writes one value, piece by piece: `name` before each member's value, and an end for each
beginning. It puts the commas. `Writer::new` writes with no whitespace, and `Writer::indented` puts each element and
member on a line of its own. `json` and `value` write a value that is JSON already, as it is.

Calls that make no JSON value are misuse: a value with no name in an object, a second value after the first, a missing
end, NaN or an infinity. A `Writer` then writes nothing more, and `finish` returns the error. So a `JsonText` is
one JSON value. `JsonText::check` makes one of a text that `parse` accepts.

`quote` gives one JSON string: `text` in quotes, with the escapes that it needs and no others.

| `JsonErrorKind` | When |
|---|---|
| `InvalidUtf8` | The text is not UTF-8. This is checked first, for the whole text |
| `UnexpectedEnd` | The text ends before its value does |
| `UnexpectedByte` | A byte that the grammar does not allow there |
| `InvalidEscape` | A backslash that starts none of the grammar's escapes |
| `LoneSurrogate` | An escape of half a surrogate pair without the other half |
| `ControlCharacter` | A character below U+0020 in a string, where only its escape may stand |
| `InvalidNumber` | A digit too few, or a zero before the first digit |
| `TrailingData` | Something other than whitespace after the value |
| `TooDeep` | Arrays and objects nested deeper than the limit |
| `TooManyValues` | More values than the limit |
| `RepeatedName` | An object with two members of one name. This is found when the object ends |
| `Misuse` | Only from `Writer::finish` |

`offset` is the byte of the text where the error is, from 0. For `Misuse` it is how much was written before it.

## Limits

| | |
|---|---|
| Nesting | 128 (`MAX_DEPTH`), unless `max_depth` says otherwise. Nothing recurses, so a higher limit does not use the stack |
| Number of values | None, unless `max_values` sets one |
| Memory of a document | A copy of its source; 40 bytes for each value and each name; and the text of the strings that have escapes. For `[0,0,0,…]` that is about 21 times the source, and a buffer that grows may have twice the room it needs |
| Time of `parse` | n log n in the text's length, from the search for repeated names |
| Time of `get` | It goes through the object's members, and past all that is inside them in one step each |

## What is proved

`rack build` checks these claims, with Rattle toolchain 0.27.376.

| | Claim |
|---|---|
| `quote` and `parse` | **Correct for strings**: `parse` accepts what `quote` writes for a text, and `as_str` of the root is that text |
| `quote` | **Correct**: its result is a JSON string of that text, by the model of RFC 8259's section 7 in `specs/Strings.antt` |
| `parse` | **Correct for strings**: a text that is one JSON string by that model, with nothing around it, is accepted, and `as_str` of the root is the text that the model gives |
| Every function and method but `fmt` | **Total**: it ends and never panics, for every input. That does not cover running out of memory or stack |
| Every index, slice and sum in them | **In bounds** |
| `elements` and `members` | A `for` loop over them **ends**, which a total crate of yours needs to know |
| Every function and method | Does nothing beside giving its result but **allocate** (`specs/Allows.antt`): no file, clock or device. A crate that proves such a limit of itself can call them |

`lemmas/Strings.antt` has the lemma that joins the first claim's two halves. A proof of your own takes it with
`from Rattle.jaws.specs.Lemmas.Strings use unquoted-quoted`.

**Only tested:** everything else. No proof says that `parse` accepts RFC 8259's grammar and nothing more, that an array,
object or number is read as it was meant, or that what a `Writer` finishes is JSON. The tests are:

- [JSONTestSuite](https://github.com/nst/JSONTestSuite), in the repository's `conformance/`: 95 texts to accept, 188 to
  refuse, and 35 where the RFC leaves the choice. Each accepted text is written again by a `Writer`, on one line and
  indented, and reads back as the same values.
- In `src/tests.rt`, each error with its offset, each limit, and each kind of misuse.

Rattle is experimental research software: a proof is checked by that toolchain, under the assumptions that the
toolchain's proof report states. A program built with proofs off has only the tests.

## Standard

RFC 8259, December 2017. Where it leaves a choice:

- **Repeated names** are refused, since two programs that read them differently can be played against each other.
  `allow_repeated_names` accepts them.
- **Numbers** of any size and precision are accepted, and kept as they were written.
- **Lone surrogates** in escapes, such as `"\ud800"`, are refused: they are no character, and a `str` cannot hold one.
- **A byte order mark** at the start is refused.
- **Nesting** has a limit.

## What it does not do

- It does not edit a document, and does not turn a program's own types into JSON or back.
- It takes a whole text, and reads no file and no socket. How long a text may be is for the caller to decide before it
  calls.
- A `Writer` does not compare names, so it writes an object with a repeated name if it is told to, which `parse` refuses.
- It writes no canonical form (RFC 8785), and reads no comments, trailing commas, `NaN` or `Infinity`.
- `quote` makes a text safe inside JSON, and not inside HTML: `</script>` stays as it is.

## Licence

Apache-2.0. The repository's `conformance/test_parsing/` holds JSONTestSuite's texts, copyright 2016 Nicolas Seriot,
under the MIT licence that is beside them. They are no part of this can.
