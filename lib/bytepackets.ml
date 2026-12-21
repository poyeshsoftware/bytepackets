type packet = { body : string; items : int }
type overflow = { record_bytes : int; capacity : int }
type event = Batch of packet | Oversized of int * overflow

type t = {
  prefix : string;
  separator : string;
  suffix : string;
  limit : int;
  room : int;
  free : int;
  count : int;
  rev : string list;
}

let create ?(prefix = "") ?(separator = "") ?(suffix = "")
    ~max_bytes ~max_items () =
  if max_items <= 0 || max_bytes <= 0 || max_bytes > Sys.max_string_length then
    invalid_arg "Bytepackets.create: invalid limits";
  let room = max_bytes - String.length prefix - String.length suffix in
  if room < 0 then invalid_arg "Bytepackets.create: framing exceeds byte limit";
  { prefix; separator; suffix; limit = max_items; room; free = room;
    count = 0; rev = [] }

let pending t = t.count

let remaining t =
  let overhead = if t.count = 0 then 0 else String.length t.separator in
  if t.count = t.limit || t.free < overhead then None
  else Some (t.free - overhead)

let flush t =
  match t.rev with
  | [] -> None, t
  | rev ->
      let contents = String.concat t.separator (List.rev rev) in
      let body = String.concat "" [t.prefix; contents; t.suffix] in
      Some { body; items = t.count },
      { t with count = 0; free = t.room; rev = [] }

let add t record =
  let n = String.length record in
  if n > t.room then Error { record_bytes = n; capacity = t.room }
  else
    let packet, base, available =
      match remaining t with
      | Some free when n <= free -> None, t, free
      | _ -> let packet, next = flush t in packet, next, next.room
    in
    Ok (packet, { base with count = base.count + 1;
                  free = available - n; rev = record :: base.rev })

let fold initial emit acc seq =
  if initial.count <> 0 then invalid_arg "Bytepackets.fold: expected empty builder";
  let send acc = function None -> acc | Some p -> emit acc (Batch p) in
  let rec loop i state acc next =
    match next () with
    | Seq.Nil -> send acc (fst (flush state))
    | Seq.Cons (value, tail) ->
        match add state value with
        | Ok (ready, state) -> loop (i+1) state (send acc ready) tail
        | Error issue ->
            let acc = send acc (fst (flush state)) in
            loop (i+1) initial (emit acc (Oversized (i, issue))) tail
  in
  loop 1 initial acc seq
