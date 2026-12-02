# Live protocol conformance fixtures

The rules of the live judge protocol live in `app/javascript/live_protocol/machine.js`. MafHost ports them to
Kotlin. These fixtures are the shared statement of what the rules do: the same judge actions must give the same
events and the same state in both implementations.

- Vitest runs every `*.json` file of this folder against `machine.js`
  (`test/javascript/live_protocol/conformance.test.js`). CI runs it, so a change of rule behaviour that does not
  update the fixtures fails.
- RSpec checks that every fixture carries `GameProtocolEvent::RULES_VERSION` (`spec/models/game_protocol_event_spec.rb`),
  Vitest that it carries `RULES_VERSION` of `machine.js`.
- MafHost copies this folder from a tagged release of the site and runs the files against its port. The path is
  stable: `spec/fixtures/live_protocol/conformance/`.

Rule references (`4.4.15`...) point to the club's rulebook; the judge's clarifications are in
`docs/superpowers/specs/2026-11-01-live-judge-protocol-design.md`. The event contract is in
`docs/superpowers/specs/2026-12-02-mafhost-api-design.md`.

## Versions

- `schema_version`: the version of this file format, now `1`. It changes only when the format below changes.
- `rules_version`: the version of the rules and the event contract, the same number as `RULES_VERSION` in
  `machine.js` and `GameProtocolEvent::RULES_VERSION`. Any change in which events an action writes, or in the state
  it leads to, changes the fixtures and bumps it in both places and in every file. A fixture added or extended for
  behaviour that stays the same (a gap in the coverage, a clearer title or `rules` text) does not bump it: the
  rules did not change, and a bump would make MafHost's writes fail with `rules_version_mismatch` for nothing.

## A fixture

One JSON object per file, one game per file. Every key is required, no other key is allowed.

```json
{
  "schema_version": 1,
  "rules_version": 2,
  "title": "One line: what the fixture shows",
  "rules": "The rules it pins, with the rulebook points",
  "players": [{"seat": 1, "role_code": null}],
  "steps": [
    {"action": {"type": "finish_deal"}, "events": [{"kind": "deal", "...": "..."}]},
    {"action": {"type": "assign_roles", "seats": [1, 3]}, "error": "roles_incomplete"},
    {"undo": true, "state": {"stage": "deal"}},
    {"undo": true, "error": "game_finished"}
  ],
  "state": {"stage": "speech", "...": "..."}
}
```

- `players`: the seats of the protocol form and the role each had there (`don`, `sheriff`, `mafia`, `peace`, or
  `null`), as `{"seat", "role_code"}` and nothing else. Names do not matter to the rules and are left out.
- `steps`: the judge's actions in order, from an empty journal. Each step is one of:
  - `{"action": A, "events": [...]}`: the action is accepted and writes exactly these events, in this order:
    the events of the action itself followed by the consequences the rules add (automatic votes, `round_closed`,
    `player_left`, `night_closed`, `vote_skipped`, `round_cancelled`). An accepted action may write no event: then
    `events` is `[]` and nothing is added to the journal.
  - `{"action": A, "error": "code"}`: the action is refused with this code and writes nothing.
  - `{"undo": true}`: the judge's undo (Ctrl+Z): the events of the last action that wrote events (one `action_id`
    group) are removed from the journal, all of them, the consequences included. An accepted action that wrote no
    event is not a group and is skipped.
  - `{"undo": true, "error": "game_finished"}`: the undo is refused because the last group holds `game_finished`; the
    journal stays as it is. A finished game cannot be undone (API spec, "Finished game"); the result is corrected in
    the protocol form. A plain `{"undo": true}` there fails the fixture.
  - Any step may add `"state"`: a partial summary checked after the step. Only the fields listed are checked, each
    must be equal.
- `state`: the summary after the last step. It lists every field of the summary.

The runner starts from the players, replays the journal after each step and compares. On the real journal every event
also carries `client_id` (unique) and `action_id` (shared by the events of one step, the unit of undo); fixtures leave
both out.

### Events

Exactly the shape of `game_protocol_events` (see the API spec, "Event contract"), every field present:

```json
{"kind": "vote", "phase": "day", "day_number": 0, "actor_seat": null, "target_seats": [5], "text": null,
 "metadata": {"voters": [1, 2, 3], "auto": []}}
```

Compared as JSON values: key order does not matter, array order does.

### Actions

`type` names the action; the other fields are the judge's input. A seat is an integer `1..10`. Fields not listed are
not sent: `machine.js` ignores unknown fields, so the runner refuses a fixture whose action has a field the table does
not list for its type, and a check that is not `{seat, result}`.

| `type` | Fields | Stage |
|---|---|---|
| `finish_deal` | `mode` (`static`, `dynamic`), `shot` (seat), `seats` (`[]` or the seat who will open as sheriff), `text` | `deal` |
| `assign_roles` | `seats`: `[don, mafia, mafia, sheriff]`; without `seats` the roles of the form are taken | `roles` |
| `set_speaker` | `seats: [seat]` | `speech` |
| `next_speaker` | | `speech` |
| `start_vote` | | `speech` |
| `nominate`, `cancel_nomination` | `seats: [seat]` | `speech` |
| `suspect`, `red`, `team`, `check_request` | `seats`, optional `actor` (seat; default the speaker) | `speech` |
| `claim` | `role` (`sheriff`, `don`), optional `actor` | `speech` |
| `shown_check` | `checks: [{seat, result}]` (`red`, `black`, `sheriff`, `not_sheriff`), optional `actor` | `speech` |
| `note` | `text` | `speech` |
| `vote_for` | `seats`: who votes for the current candidate (in a lift vote: who votes to lift) | `vote` |
| `shoot` | `seats: [seat]`: every black shot this seat | `night_shot` |
| `miss_shot` | for the next black still to shoot: `seats: [seat]`, or `miss` (`no_shot`, `tactical`) | `night_shot`, `night_miss` |
| `don_check`, `sheriff_check` | `seats`: `[seat]` or `[]` (no check) | `night_don`, `night_sheriff` |
| `best_move` | `seats`: three seats, or none to record "named none" | `best_move` |
| `will` | `sheriff`, `wheel` (seats), `red`, `black` (seat lists), `text` (free text, never read for seats) | `leaving` |
| `finish_leaving` | | `leaving` |
| `foul`, `tech`, `remove_player`, `cancel_foul`, `cancel_tech` | `seats: [seat]`, or none for the speaker | any but `deal`, `roles`, `finished` |
| `finish_game` | `result` (`peace_victory`, `mafia_victory`, `draw`); default the pending result | any but `deal`, `roles`, `finished` |

### Errors

`wrong_stage`, `unknown_action`, `one_seat_required`, `seat_empty`, `not_alive`, `seats_required`, `already_candidate`,
`already_nominated_today`, `not_candidate`, `text_required`, `role_required`, `checks_required`, `own_check`,
`check_twice`, `result_required`, `roles_incomplete`, `already_voted`, `three_seats_required`, `will_empty`,
`own_seat`, `red_and_black`, `no_sanction`; an undo is refused with `game_finished`. When several apply, the first in the order `machine.js` checks wins; the
fixtures pin the cases that matter.

### State summary

Seat keys of objects are strings, as in JSON. Seat lists are in the order the rules build them unless said otherwise.

| Field | Value |
|---|---|
| `stage` | `deal`, `roles`, `speech`, `vote`, `best_move`, `leaving`, `night_shot`, `night_miss`, `night_don`, `night_sheriff`, `finished` |
| `day` | the day being played; the night after day N keeps N |
| `speaker` | the seat speaking, or `null` |
| `first_speaker` | the seat that opens the day's speeches, or `null` before the roles |
| `candidates` | the day's nominees, in nomination order |
| `nominated_by` | `{"seat": nominee}`: who nominated whom today |
| `round` | `null` outside a vote, else `{type, candidates, votes}`: `type` `main`, `repeat` or `lift`; `votes` maps a candidate seat (or `"lift"`) to its voters |
| `leaving` | the seats still to give a leaving speech |
| `no_vote_day` | the day whose vote a removal cancelled, or `null` |
| `alive` | the seats still in the game, ascending |
| `out` | `{"seat": {reason, sanction}}` for every seat out: `reason` `killed`, `voted`, `removed`; `sanction` `foul` or `tech` when the 4th foul or the 2nd technical foul removed him, else `null` |
| `fouls`, `tech` | `{"seat": count}` for every seat with at least one |
| `roles` | `{"seat": role}` for every seat with a role |
| `zero_departures` | the seats that left in the zero circle (day 0, not at night), in order |
| `pending_result` | `peace_victory`, `mafia_victory`, or `null` while the game goes on |
| `draw_suggested` | `true` after three nights in a row with no change in the number of living players |
| `deal` | `{mode, shot, sheriff, text}` from the deal, each `null` when not given |
| `result` | the result written by `game_finished`, or `null` |

## Changing the rules

1. Change `machine.js` and its unit tests.
2. Run `npm test`. Each failing fixture names the step and the event or state field that differs.
3. Update the fixtures by hand, and add one when the change brings a new case. Review every changed event against the
   rules: the diff of this folder is what MafHost has to port.
4. Bump `RULES_VERSION` in `machine.js`, `GameProtocolEvent::RULES_VERSION` and `rules_version` in every file.
5. A new file format (a new step kind, a new summary field) bumps `schema_version` in the files and in the runner, and
   is described here.

## The judge's rulings

The judge ruled on the behaviours these fixtures first pinned as doubtful (gh-1299). Rules version 2 follows the
ruling:

- The day-0 best move (4.4.20) scores as usual, however many left in the zero circle. "Без баллов" (6.11.4) is for the
  night best move of the first-night victim only (`removal_during_vote_decided.json`).
- A best move, three seats or a decline, is accepted only in the `best_move` stage. A leaving speech without that stage
  refuses it with `wrong_stage`: after a self-break (`self_break.json`) and for a victim of a later night after a
  first-night miss (`no_best_move_after_first_night_miss.json`).
- Confirmed as it is: a nomination burns when the nominee is removed. In `fouls_and_tech.json`, after the removal drops
  candidate 7, `nominated_by` keeps `{"1": 7}`, so seat 1 cannot nominate again that day (`already_nominated_today`).
  In practice it does not matter: a removal cancels the day's vote (4.4.15).
- Kept as it is, a technical step and not a rule: after the leaving speech that ends the game with a peace victory,
  the stage stays `leaving` with an empty `leaving` list until `finish_game` (`peace_victory.json`).

The will's text is not parsed: seats in it mean nothing to the rules. The judge's screen fills `sheriff`, `wheel`,
`red` and `black`; `machine.js` takes them as given.
