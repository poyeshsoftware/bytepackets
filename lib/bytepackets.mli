(** Ordered, byte-limited batching for already encoded records.
    Sizes refer to OCaml string bytes including any framing. *)

type t
(** Immutable builder. Keep the returned builder after each accepted input. *)

type packet = private { body : string; items : int }
(** A completed, nonempty group of records. The body can be empty if
    empty strings were deliberately supplied without framing. *)

type overflow = private { record_bytes : int; capacity : int }
(** The record is too large even for a fresh packet. Capacity excludes
    prefix and suffix. No source text is retained in this error. *)

val create :
  ?prefix:string -> ?separator:string -> ?suffix:string ->
  max_bytes:int -> max_items:int -> unit -> t
(** Start empty. Framing strings default to empty. Both limits must
    be positive and [max_bytes] cannot exceed [Sys.max_string_length].
    Raises [Invalid_argument] for invalid limits or oversized framing. *)

val pending : t -> int
(** Number of currently buffered records. *)

val remaining : t -> int option
(** Largest next record in bytes that still fits this packet, taking the
    next separator into account. [None] means even an empty record would
    force a boundary. [Some 0] means an empty record is still possible. *)

val add : t -> string -> (packet option * t, overflow) result
(** Add one record. On success a previous packet may have been completed.
    The new state always contains the supplied record. On error the original
    state is reusable. A full packet is emitted on the next boundary or flush. *)

val flush : t -> packet option * t
(** Emit pending records, including framing, and return an empty builder
    with the same configuration. An empty flush produces [None]. *)

type event = Batch of packet | Oversized of int * overflow
(** The integer is a one-based input position. *)

val fold :
  t -> ( 'a -> event -> 'a ) -> 'a -> string Seq.t -> 'a
(** Consume a finite sequence once. Flush before each rejection to preserve
    order, then continue with the next record. Flush once more at end.
    The initial builder must be empty or [Invalid_argument] is raised.
    Exceptions from the input or consumer propagate. *)
