# Guided review

Plays a batch of changes in the running program, one card per change, so a person can judge them where they live
instead of from a list. `review.py`, `page.py` and `card.js` know nothing about any project: to use this elsewhere, copy
this folder and write a tour (and a target, if the program isn't a web page).

    python3 dev/review/review.py                   the tours and their steps
    python3 dev/review/review.py 0.3.0-auto        play one (--from 4)
    python3 dev/review/review.py 0.3.0-auto --auto    check that every step and value can be shown

Write the tour while making the changes: the clicks and values you tested with are the ones to show. Run it with
`--auto` before handing it over. The answers are in `feedback.local/review-<tour>.md` (not in git); stopped halfway,
`--from N` takes it up again and keeps them.

## A tour: `tours/<name>.json`

`title`, `target` (a file in `targets/`: `beamng`, `web`) and `steps`, each with:

| Key | What |
|---|---|
| `title`, `ref` | the change, and its issue and commit |
| `before`, `now`, `look` | what it was, what it is, what to judge. Plain words: the reader hasn't seen the code |
| `at` | CSS selector of what changed: gets the ring, and must be on screen |
| `do` | actions that bring up the state |
| `undo` | actions that put things back. Always run, also after a failure; made-up states are dropped before them |
| `values` | the same step with different values, each with a `name`: a button per value on the card |
| `fake` | what is made up in this step, when something is: shown on the card |

An action is a list, its name first:

| Action | Does |
|---|---|
| `["click", selector, text?, n?]` | a click where a mouse would land; fails if something covers it. `text`: the whole text, `"~part"` for a part. `n`: which match, from 0 |
| `["fill", selector, value]`, `["wheel", selector, notches]` | text into an input; the mouse wheel (positive: down) |
| `["see", selector, text?, seconds?]`, `["gone", ...]` | wait until it's shown, or gone |
| `["js", code]` | JavaScript in the page |
| `["call", code]`, `["keep", name, code]` | code in the program behind the page (BeamNG: GE Lua); `keep` stores the result as a value |
| `["force", event, patch]`, `["unforce"]` | made-up state: these values go over what the page receives as that event |
| `["if", selector, actions]` | only when that is on screen |
| `["first", name, values, actions]` | tries the actions with each value until they work |

`"$name"` (or `"$name.key"`) is that value; `${name}` inside a text puts it there as source code, for `call`. Values come
from the step's `values`, `keep` and `first`.

## A target: `targets/<name>.py`

A class `Target(Page)`: `raw_js(code)` runs JavaScript in the page; `call(code)` and `literal(value)` if there is a program
behind it; `CARD`: the page's event hub for `force`, which events, what typing needs, the panels the card should avoid;
`RESEND`: how to ask again for events that only come on a change. `beamng.py` is the full example. `web.py` serves any web
page that loads its script (no `call` or `force`). Something without a page can still use steps with only texts, on a
blank page.
