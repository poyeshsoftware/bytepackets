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
