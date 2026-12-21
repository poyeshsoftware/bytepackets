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
