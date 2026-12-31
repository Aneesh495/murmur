# Symbolic timeline algebra

This is a standalone educational mathematical model of ordered labelled intervals, independent of media and rendering. Every endpoint is an exact nonnegative rational. Runs are half open and have unit slope, so output coordinate `p` maps to a label and a source coordinate. The model concatenates runs in the declared order and canonicalizes only adjacent runs with the same label and contiguous source coordinates. Repeated or reordered intervals are preserved.

`timeline-point` uses binary search on cumulative output starts. `timeline-compose` takes an ordered list of half-open windows in the prior output; it intersects each window with successive runs and translates each intersection into source coordinates. It uses exact arithmetic, rejects invalid endpoints, and never enumerates positions. The bounded run budget rejects oversized inputs and intermediate output rather than returning partial maps.

Example: the abstract runs `((a 0 3) (b 10 12) (a 1 3))` composed with windows `((4 7) (0 1) (1 4))` produce `((b 11 12) (a 1 3) (a 0 3) (b 10 11))`. Repeating a source label does not imply merging noncontiguous source coordinates. Neither this model nor its proofs claims to represent actual signal processing, content, or edited media.

Acceptance: independent small integer token expansion, every ordered pair of valid windows on six abstract inputs, exact fractional boundary and large-coordinate examples, canonical output and invalid-input controls. Inverse queries preserve every preimage in ascending output order. The exact source multiplicity sweep returns a canonical partition of a requested interval, including zero-depth gaps. For integer controls its depth equals the number of independently enumerated token preimages; summing depth times interval length conserves total represented source measure. Labels are mathematical tokens only. Future milestones: composition laws and detached certificates, native offline interface and reproducible educational package.

## Detached composition certificate

The certificate is a versioned symbolic datum containing the canonical output
runs and exact maximal intersection rows. Each row records the window index,
output start/end, input start/end in the prior timeline, original symbolic
label and source start/end. It represents all nonempty windows in their
declared order, including copies and reordered slices.

The independent verifier reconstructs a linear table from the original
canonical runs. It does not use the producer, binary search or composition.
It checks exact complete coverage of every window, maximal boundaries,
rational shift, output continuity, no extra rows and canonical output runs.
The bounded linear-scan work envelope returns `unknown` before verification
if the conservative work estimate exceeds the budget. Malformed or forged
certificates are `invalid`; only a fully verified certificate is `valid`.
Native tests include 1,776 ordered pairs, direct independent token
materialization, fractional coordinates and deliberately altered rows.

## Flattening a chained window program

The `timeline-flatten-windows` operation computes direct windows for a
two-stage selection without expanding a coordinate into a token. It treats
the first window program as an abstract coordinate map and composes the
second program with that map, preserving order, copies, and exact rational
boundaries. Applying the flattened windows to the original run list has
the same canonical result as composing both stages. The documented bound
is per-stage run/window count; no claim about actual media processing is
involved. Native controls compare both algebraic orders against direct
independent finite token slicing, including empty and invalid stages.

## Native mathematical command interface

From a clean checkout, run with Guile 3:
`guile --no-auto-compile -L src scripts/symbolic-study.scm --help`.
The standalone command accepts only canonical rational numeric tokens and
restricted abstract labels. Its `compose`, `verify`, `flatten`, `inverse`
and `profile` modes operate entirely on literal symbolic interval fixtures.
The composition output contains one status line, canonical run tokens
and detached maximal-row tokens; feed the same fixture and token groups to
`verify` to independently replay. No input text is evaluated as Scheme code,
and no source paths, audio or recordings are accepted. Invalid and bounded
unknown evidence return nonzero distinct status. Independent subprocess
acceptance covers fractional, duplicated, reordered, missing and malformed
evidence.

## Reproducible offline source package

Run `python3 scripts/package_symbolic_study.py pack /tmp/murmur-symbolic-study.tar.gz`
and `python3 scripts/package_symbolic_study.py verify /tmp/murmur-symbolic-study.tar.gz`.
The package carries ten explicit mathematical source inputs and a deterministic
manifest, excluding every media, signal processing and rendering module.
The relocated package builds no external dependencies, runs native Guile
tests and independent command acceptance from outside its source directory,
and produces a byte-identical repack. The inherited project license is
included. Hosted CI preserves the artifact after native acceptance.


## Shared maximal-intersection cursor

For each nonempty window, one binary search locates the first canonical
entry. Subsequent intersections advance to the next contiguous output entry
until the window's end. With n canonical runs, w nonempty windows, and k
raw maximal pieces, traversal costs O(w log n + k); each output boundary
and source shift is computed in exact rational arithmetic. Empty windows
consume no search and retain their positional index in detached certificates.
The raw piece budget is checked independently of any canonical merging.

The certificate producer uses the same single traversal to emit maximal
rows and derives its canonical claim by normalizing their source-run
projection. It does not call composition for a redundant first pass.
The independent verifier still reconstructs its own linear table and
checks rows, coverage, and canonical output, including the same conservative
work cap. The work-reporting interfaces expose actual initial searches and
raw pieces, not wall time. Tests use an independent per-window literal
intersection oracle, fractional endpoints, repeated and reordered windows,
empty selections, and raw-output budget rejection.

The inverse index is independently lazy: it partitions by symbolic label
and prunes exact source intervals by subtree minimum start and maximum end.
It preserves every occurrence rather than folding coincident source ranges.

## Label-indexed multiplicity profiles

A range query prunes a label subtree whenever its smallest start is not
less than the requested end, or its greatest end is not greater than the
requested start. Every retained interval is individually clipped to the
half-open requested interval before producing two signed endpoints;
coincident endpoints are grouped and zero-depth gaps remain explicit.
For v visited tree nodes and m nonempty clipped intervals, the sweep
cost is O(v + m log m) after the shared lazy index has been constructed.
Highly overlapping inputs still require every matching entry; sparse
range queries benefit from the subtree bounds. Independent finite source
token tests remain the oracle for multiplicity and conservation, with
fractional, empty, touching, sparse and coincident controls.

## Traversal diagnostics on the command line

The optional `compose-work`, `inverse-work`, and `profile-work` modes
accept exactly the same tokens as their ordinary counterparts. They append
one diagnostic line after the ordinary successful output:

- `work searches N pieces K` counts the nonempty-window entry searches
  and maximal raw intersections visited during certificate production.
  Certificate verification remains independent and its work is not counted.
- `work visits V` counts actual non-null label-index nodes visited by
  an inverse or multiplicity query, including nodes whose subtree bounds
  reject the query. Index construction, sorting, and output are not counted.

For example, `compose-work a,0,3 b,10,12 -- 1/2,7/2 0,0` returns
one search and two pieces, with the same verified certificate as
`compose`. An absent label or empty profile visits zero nodes; coincident
intervals can require visiting every node. These counters are not timing
or memory measurements. Invalid input still exits 2; a composition exceeding
the independent verifier's budget exits 3 with only `status unknown`.
The offline source package exercises the actual installed commands on
sparse fractional, reordered, repeated, absent, empty and coincident fixtures.
