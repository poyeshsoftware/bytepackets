open Bytepackets

let invalid f =
  match f () with
  | exception Invalid_argument _ -> ()
  | _ -> failwith "expected Invalid_argument"

let accept state row =
  match add state row with
  | Ok (None, state) -> state
  | _ -> failwith "expected buffered record"

let () =
  invalid (fun () -> create ~max_bytes:0 ~max_items:1 ());
  invalid (fun () -> create ~max_bytes:9 ~max_items:0 ());
  invalid (fun () -> create ~prefix:"ab" ~max_bytes:1 ~max_items:1 ());
  let s = create ~prefix:"[" ~separator:"," ~suffix:"]" ~max_bytes:4 ~max_items:2 () in
  assert (fst (flush s) = None);
  let t = accept s "é" in
  assert (pending t = 1 && pending s = 0 && remaining t = None);
  invalid (fun () -> fold t (fun () _ -> ()) () Seq.empty);
  (match add t "abc" with
   | Error e -> assert (e.capacity = 2 && e.record_bytes = 3)
   | _ -> failwith "oversize");
  let packet, cleared = flush t in
  assert ((Option.get packet).body = "[é]" && pending cleared = 0);
  let empty = create ~prefix:"[" ~suffix:"]" ~max_bytes:2 ~max_items:1 () in
  assert (remaining empty = Some 0);
  assert (remaining (accept empty "") = None);
  assert (fold s (fun n _ -> n+1) 0 Seq.empty = 0)

(* Independent reference implementation: rebuild candidate strings to decide
   whether they fit, instead of maintaining incremental counters. *)
let reference bytes items sep inputs =
  let body xs = "[" ^ String.concat sep xs ^ "]" in
  let batch = function [] -> [] | xs -> [Ok (body xs, List.length xs)] in
  let rec go i acc = function
    | [] -> batch acc
    | x :: xs ->
        let next = acc @ [x] in
        if String.length (body [x]) > bytes then
          batch acc @ (Error i :: go (i+1) [] xs)
        else if List.length next > items || String.length (body next) > bytes then
          batch acc @ go (i+1) [x] xs
        else go (i+1) next xs
  in go 1 [] inputs

let () =
  Random.init 4321;
  for _case = 1 to 3000 do
    let bytes = 2 + Random.int 30 and items = 1 + Random.int 8 in
    let sep = String.make (Random.int 4) ',' in
    let rows = List.init (Random.int 40) (fun _ -> String.make (Random.int 14) 'x') in
    let s = create ~max_bytes:bytes ~max_items:items ~prefix:"[" ~suffix:"]" ~separator:sep () in
    let save acc = function
      | Batch p -> Ok (p.body,p.items) :: acc
      | Oversized (i,_) -> Error i :: acc in
    assert (List.rev (fold s save [] (List.to_seq rows)) = reference bytes items sep rows)
  done;
  let rec large i () = if i = 100000 then Seq.Nil else Seq.Cons ("", large (i + 1)) in
  let s = create ~max_bytes:1 ~max_items:10 () in
  assert (fold s (fun n _ -> n+1) 0 (large 0) = 10000)
