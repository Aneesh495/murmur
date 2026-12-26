# Symbolic timeline algebra

This is a standalone educational mathematical model of ordered labelled intervals, independent of media and rendering. Every endpoint is an exact nonnegative rational. Runs are half open and have unit slope, so output coordinate `p` maps to a label and a source coordinate. The model concatenates runs in the declared order and canonicalizes only adjacent runs with the same label and contiguous source coordinates. Repeated or reordered intervals are preserved.

`timeline-point` uses binary search on cumulative output starts. `timeline-compose` takes an ordered list of half-open windows in the prior output; it intersects each window with successive runs and translates each intersection into source coordinates. It uses exact arithmetic, rejects invalid endpoints, and never enumerates positions. The bounded run budget rejects oversized inputs and intermediate output rather than returning partial maps.

Example: the abstract runs `((a 0 3) (b 10 12) (a 1 3))` composed with windows `((4 7) (0 1) (1 4))` produce `((b 11 12) (a 1 3) (a 0 3) (b 10 11))`. Repeating a source label does not imply merging noncontiguous source coordinates. Neither this model nor its proofs claims to represent actual signal processing, content, or edited media.

Acceptance: independent small integer token expansion, every ordered pair of valid windows on six abstract inputs, exact fractional boundary and large-coordinate examples, canonical output and invalid-input controls. Future milestones: inverse and multiplicity queries, composition laws and detached certificates, native offline interface and reproducible educational package.
