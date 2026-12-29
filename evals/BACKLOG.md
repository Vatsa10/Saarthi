# Backlog
- `read_page` over the size limit returns an error and costs a step. Return the tree cut at the limit, with a note.
- `g1-metro` never reached 25,000 tokens, so compaction was not exercised. Lower `-compactAt` and `-summariseAt` in the task.
- A run that reaches the token cap ends without an answer, even when its notes hold most of it.
- Replaced as blocked: `b3-openlibrary` (search leads to a human verification page) by `b3-recipes`.
