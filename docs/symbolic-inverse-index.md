# Label-indexed inverse interval queries

The timeline is an ordered exact-rational map. A source label and point can have arbitrarily many output occurrences; inverse queries must preserve all multiplicities and ascending output positions.

The first inverse query lazily partitions entries by label, sorts each partition by source start, and builds a balanced median tree. Each subtree stores its smallest source start and greatest source end. When the query is below the lower bound or at or above the upper bound, that subtree cannot contain a matching half-open interval. For each remaining node, its own interval is checked, both children are searched, and matches are ordered by their output coordinates. Equal starts and coincident intervals are retained independently.

Building an index costs O(n log n) time and O(n) space for n canonical runs. For an already indexed label, a query visits v nodes and sorts k matches, taking O(v + k log k) time. Disjoint sparse intervals prune most nodes; in the worst case heavily overlapping intervals visit every entry for that label. Construction is deferred so timeline creation and forward-only queries incur no index build cost. The native test checks sparse, touching, absent, coincident and fractional cases, with an operation-count diagnostic; no wall-clock speed claim.
