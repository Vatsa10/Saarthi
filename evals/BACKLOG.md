# Backlog
- `read_page` over the size limit returns an error and costs a step. Return the tree cut at the limit, with a note.
- `g1-metro` never reached 25,000 tokens, so compaction was not exercised. Lower `-compactAt` and `-summariseAt` in the task.
- A run that reaches the token cap ends without an answer, even when its notes hold most of it.
- Replaced as blocked: `b3-openlibrary` (search leads to a human verification page) by `b3-recipes`.
- d1-redbus: after a filter, each new part of a long list costs a full read. Let `get_page_text` return only what is new since the last read, or start at an offset.
- `get_page_text` and `read_page` results stay in the context until compaction at 80,000 tokens. Test a lower limit for cost.
