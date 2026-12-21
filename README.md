# Bytepackets

Send an ordered sequence of already encoded records to an endpoint with
two independent limits: maximum body bytes and maximum records per call.
The library counts framing and separators, preserves order and reports a
record that cannot fit even in an empty request.

It has no runtime dependencies outside OCaml's standard library. It does
not perform HTTP requests, encode JSON or decide retry policy. The same
batcher can write a local export or send messages through a queue.

## Install and run

With OCaml 4.08 or newer and Dune 2.9 or newer, from a source checkout:

```sh
dune runtest
dune exec examples/uploads.exe
dune exec examples/manual.exe
```

Until the public OPAM index includes the package, install directly from
the tagged source with `opam pin add bytepackets.0.1.0 git+https://github.com/poyeshsoftware/bytepackets.git#v0.1.0`.
Add `bytepackets` to the libraries field of your Dune executable.

## Example 1. Upload a sequence of JSON numbers

The service accepts nine body bytes and up to three records. Two square
brackets consume two bytes. The first two records occupy six bytes with
a one-byte comma between them. This fills the first request exactly.

```ocaml
open Bytepackets

let config =
  create ~prefix:"[" ~separator:"," ~suffix:"]" ~max_bytes:9 ~max_items:3 ()

let emit (accepted, rejected) = function
  | Batch p ->
      Printf.printf "%d bytes: %s\n" (String.length p.body) p.body;
      accepted + p.items, rejected
  | Oversized (line, e) ->
      Printf.printf "reject %d: %d bytes, capacity %d\n"
        line e.record_bytes e.capacity;
      accepted, rejected + 1

let () =
  let values = ["12"; "3456"; "0"; "12345678"; "42"; "7"; "9"; "8"] in
  let totals = fold config emit (0,0) (List.to_seq values) in
  assert (totals = (7,1))
```

Expected output:

```text
9 bytes: [12,3456]
3 bytes: [0]
reject 4: 8 bytes, capacity 7
8 bytes: [42,7,9]
3 bytes: [8]
```

The fourth input is eight bytes on its own. It is quarantined instead of
being split into invalid fragments. The fold emits the pending zero first,
so events stay in input order. The three-item limit closes the next batch
even before the byte budget is exhausted.

For JSON strings and objects use a proper serializer before passing each
record to the builder. Quoting, backslashes, escape sequences and UTF-8
encoding all affect byte length. If the service measures compressed size
or includes protocol headers, this body budget alone is insufficient.

## Example 2. Keep filling a batch after rejecting an item

The low-level builder is useful for timer-driven flushes or a pipeline
where rejected rows go to a separate log. Unlike fold, the caller decides
whether an error should interrupt the pending packet.

```ocaml
open Bytepackets

let start = create ~max_items:2 ~max_bytes:8 ~separator:"|" ()

let append builder record =
  match add builder record with
  | Error e ->
      Printf.printf "quarantine %d-byte record\n" e.record_bytes;
      builder
  | Ok (ready, next) ->
      Option.iter (fun p -> print_endline p.body) ready;
      next

let () =
  let last = List.fold_left append start ["A"; "too-long!"; "B"; "C"] in
  let ready, cleared = flush last in
  Option.iter (fun p -> print_endline p.body) ready;
  assert (pending cleared = 0)
```

The output is a rejection notice followed by `A|B` and `C`. The rejected
record did not disturb A. Because the error went to a different channel,
the notice comes before the first completed packet. Choose fold if the
relative ordering of rejections and accepted data matters.

## API reference

| Operation | Result | Detail |
|---|---|---|
| create | Empty builder | Framing is optional. Both positive limits are mandatory. |
| pending | Buffered item count | Counts even zero-byte records. |
| remaining | Next record capacity | Includes the cost of the next separator in its calculation. |
| add | Previous packet option and replacement builder, or overflow | Keep the returned state after success. |
| flush | Optional packet and empty builder | Safe to call repeatedly, including on an idle timer. |
| fold | Final accumulator | Starts with an empty builder and consumes the sequence once. |

See the [annotated public interface](lib/bytepackets.mli) for the precise
types and exceptions. The builder is immutable. Reusing an earlier state
deliberately creates another branch of output. Keep only the newest state
in a long-running process.

### Distinguishing empty capacity from a full packet

With a four-byte budget and a one-byte separator, adding "abc" leaves
exactly enough space for the separator and a zero-byte next item.
remaining returns Some 0. If the item count is already at its maximum,
it returns None. Neither result says whether the empty string is meaningful
in your format. Empty strings are valid data for some protocols and invalid
JSON tokens unless explicitly encoded as a quoted string.

### Failure and retry policy

An invalid configuration raises Invalid_argument at creation. An oversized
record produces a size report without retaining its contents. Callers
that need the original record should use add or keep a source offset.
Input and consumer exceptions propagate.

The library confirms construction, not delivery. Save a checkpoint only
after the receiver acknowledges a packet. If a timeout leaves the outcome
uncertain, retry with the same idempotency key. A record index alone may
change between exports. For a [backgammon](https://boardgammon.com/) match
archive, pair a match identifier with a fixed export revision before
generating packet IDs. In a [chess](https://boardgammon.com/chess/)
tournament export, include the event ID so board numbers cannot collide.

## Cost and verification

Adding a fitting record uses a constant number of size checks and retains
one more string reference. Flush reverses the list and builds the body,
taking time proportional to the current item count plus its bytes. The
implementation can temporarily hold both the joined content and the
framed body. Reserve headroom for those allocations. A finite item limit
keeps a stream of empty strings bounded.

Tests include exact fits, an oversized item between successful records,
UTF-8, repeated flushes and a stream of 100,000 empty records. A seeded
test compares 3,000 inputs against a slower implementation that rebuilds
the tentative string for each decision.
