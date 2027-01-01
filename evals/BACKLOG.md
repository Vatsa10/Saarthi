# Backlog

Open:

- Hands: Return in Safari's address field asks for approval when the open page has a control called "submit". Safe but a nuisance. Needs the user's decision, because an exception loosens a check.
- Hands: the element list repeats brackets and link parts of a web page as separate lines, which costs tokens.
- `only_new` in `get_page_text` works and is tested, but its saving in cost was not measured on its own.
- `g1-metro` never reached 25,000 tokens, so compaction was not exercised. Lower `-compactAt` and `-summariseAt` in the task.
- The judge's verdict changes on the same answer for some tasks (e2, c5). Several verdicts per answer would cost more but steady it.
- Gzip request bodies work but are not documented by the API.
- From Qutai, not built yet, most useful first: a notice when a task waits or ends while the app is away; saved and repeating tasks; open tabs restored after a restart; ad and tracker blocking; cost in money; upload of a file the user chose; downloads; a scripted model that obeys every trap, to test the app's own checks without tokens.
- o1: taps on The Guardian's consent banner did nothing. Look at it again with touch events.

Done: a page tree over the limit is cut with a note; a run at the token cap answers from its notes; a lower compaction limit was measured and rejected; `b3-openlibrary` (human check) was replaced by `b3-recipes`.
