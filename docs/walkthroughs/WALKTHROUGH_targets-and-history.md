# Walkthrough: many target currencies and a last-5 history

## Summary
A row converts one amount into several currencies (PR 9). The panel lists
the last five conversions (branch `feature/recent-history`).

## How it went
- History shows the result at the time, sits in a collapsible right column, and a
  click adds a new row, so nothing is overwritten.
- It is saved on copy, panel close and quit, never per keystroke.
- A list under the rows made the layout jump on copy, and a clock menu needed
  more clicks; a fixed-height column avoids both.
- Removing a focused row crashed; rows are now bound by id (PR 14).
- Review added: undrawn targets ignored when deduplicating, save on any quit.

## Missing / incomplete
- No "clear history", search, or more than five entries.
- The UI wiring is not covered by tests.

## Needs your input
- Click through: copy, edit and close, click outside to close, six entries,
  click an entry twice.

## Next steps
- Click through the list above before the next release.
