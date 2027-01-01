# MafHost API: external clients of the live protocol

- Epic: gh-1271 / vm-5mn2 (API for MafHost), gh-1272 / vm-czat (overlay: host phase, timer, OBS scenes)
- This task: gh-1273 / vm-5mn2.1
- Brainstorm: Port-Royal/MafHost#415
- Builds on: the live judge protocol spec (`2026-11-01-live-judge-protocol-design.md`) and the code as of this
  branch: deal before roles (#1267), structured wills (#1269), speech moves by another player with `speech_seat`,
  `claim` and `shown_check` (#1268), the killed don and sheriff still checking (#1265)
- Status: draft, waiting for the owner's approval

## Why

MafHost is the Android app of the game host. It runs the whole game natively: seats, fouls, nominations, votes,
nights, timers, music. The site stays the source of truth for the protocol. MafHost becomes a second client of the
live protocol journal, next to the web page `/judge/protocols/:slug/live`.

Decisions taken in the brainstorm and not reopened here:

- token-authenticated JSON API;
- MafHost ports the rules of `app/javascript/live_protocol/machine.js` to Kotlin, drift is guarded by shared
  conformance fixtures (gh-1278);
- one writer per game at a time;
- the phone reaches the site over the internet only. There is no network path between the phone and the OBS PC: the
  overlay page in OBS gets everything from the site.

This document is the contract the MafHost architecture task (T16.1.1) references. It defines the API only. Every
visible change it implies is decided in the `ux-confirm` issues listed under "UI approval".

## Goals

- MafHost lists the games it can lead, reads a game with its seats and roles, reads its journal.
- MafHost writes the journal exactly as the web page does: same events, same server checks, same overlay broadcasts.
- A retry after a lost response always succeeds. A write the server refuses is refused for a stated reason.
- One writer per game, with an explicit take over.
- MafHost reports the host phase and timer; the overlay shows them and switches OBS scenes.
- Nothing new leaks a role or the journal to the public.

## Non-goals

- Game rules on the server. The server checks the shape of an event and applies its outcome, as today; it does not
  replay the journal to judge whether a move was legal. A token holder can write any well-formed journal, the same
  trust the web page has.
- Creating games, editing seats or points. Those stay in the protocol form. (Possible later work, see "Open
  questions".)
- Push to MafHost. MafHost is the writer; while it is not, it polls (see "Read-only mode").
- A public API. Every endpoint needs a judge's token.

## Conventions

- Base path `/api/v1`. JSON in and out, `Content-Type: application/json`. Unknown request fields are ignored.
- A game is addressed by its slug, the same one the web uses (`/judge/protocols/:slug/live`).
- Times are ISO 8601 in UTC with milliseconds (`2026-12-02T18:04:11.532Z`). Durations are integer milliseconds.
- Seats are integers `1..10`. Seat keys inside JSON objects are strings (`"7"`), because JSON keys are.
- Errors use one envelope:

```json
{ "error": { "code": "writer_conflict", "message": "Another writer leads this game", "details": {} } }
```

  `code` is stable and meant for the client; `message` is English for logs and may change; `details` depends on the
  code and may be empty.

## Authentication and access

Personal API tokens (gh-1274). A user with `can_manage_protocols?` (admin or judge grant) creates a named token per
device in the profile; the value is shown once and only a digest is stored; `last_used_at` is tracked; a token can be
revoked.

Every request carries `Authorization: Bearer <token>`. No cookies, no CSRF token, no session. The request runs as the
token's user with the same rule as the web live protocol, `User#live_protocol_access?`:

`can_manage_protocols? && FeatureToggle.enabled?("live_protocol")`

| Situation | Status | `code` |
|---|---|---|
| No `Authorization` header, malformed header, unknown token, revoked token | 401 | `unauthenticated` |
| Valid token, but the user lost the grant, or `live_protocol` is off | 404 | `not_found` |
| Unknown game slug | 404 | `not_found` |

401 responses carry `WWW-Authenticate: Bearer`. 404 for missing access matches the web, which answers `head
:not_found` so a non-judge cannot tell the feature exists. The client tells the user "token rejected" on 401 and
"no access" on 404 for the games list; it cannot and should not tell a missing game from missing access.

## Endpoints

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/v1/me` | Check the token: the account and the device it is connected as |
| GET | `/api/v1/games` | Games the host can lead: today and in progress, by table |
| GET | `/api/v1/games/:slug` | Game details: seats, players, roles, status, result, writer, host state |
| GET | `/api/v1/games/:slug/events` | The journal, ordered |
| POST | `/api/v1/games/:slug/events` | Append a batch of events (also finishes the game) |
| DELETE | `/api/v1/games/:slug/actions/:action_id` | Delete one action (undo / delete from the middle) |
| POST | `/api/v1/games/:slug/writer` | Claim the game, or take it over |
| DELETE | `/api/v1/games/:slug/writer` | Release the claim |
| PUT | `/api/v1/games/:slug/host_state` | Report phase and timer for the overlay |

Write endpoints are the POST/DELETE on events, actions and writer, and the PUT on `host_state`.

The music endpoints under `/api/v1/music` (playlists, changes, inventory, removals) share the authentication, the
conventions and the error envelope of this API but answer to the `music_sync` toggle instead of `live_protocol`; they
are specified in `2026-12-21-music-playlist-sync-design.md`.

### GET /api/v1/me

Who the token belongs to. MafHost calls it to connect a site and to check the connection (Port-Royal/MafHost#498,
#499). It takes no parameters and changes nothing but the token's `last_used_at`.

```json
{
  "user": { "id": 42, "name": "Mr. Wolf" },
  "token": { "name": "Pixel 8 стол 1" }
}
```

- `user.id`: the account's id on this site, an integer. It never changes, so a client keys what it stores per account
  on the site address plus this id (gh-1518).
- `user.name`: the name of the user's claimed player, or the user's email when no player is claimed. For display only:
  it changes when the user claims a player.
- `token.name`: the name the judge gave the token (the device) in the profile.

It answers with the rules of "Authentication and access", and with nothing else:

- `200`: the token is valid and its user has access.
- `401 unauthenticated` with `WWW-Authenticate: Bearer`: no `Authorization` header, a malformed one, an unknown or a
  revoked token. A signed-in web session without a token is a 401 too. The client says "token rejected".
- `404 not_found`: a valid token whose user lost the grant, or the `live_protocol` toggle is off. `last_used_at` is
  still recorded. The client says "no access".

Errors use the envelope, e.g. `{"error": {"code": "unauthenticated", "message": "Missing or invalid API token",
"details": {}}}`; `details` is always empty here. Every answer is `Cache-Control: private, no-store`.

### GET /api/v1/games

Query parameters:

- `filter`: `today` (played today, any result), `in_progress` (every game in progress, including one left unfinished
  on a past day), or omitted for both together.
- `table`: a table number. Table 1 also matches games saved without a table number, as `Game.at_table` does.

An empty `filter=` or `table=` counts as omitted. An unknown `filter`, or a `table` that is not a positive decimal
integer (digits only; a leading zero is allowed), answers `422 invalid_parameter`; `filter` is checked first.

"Today" is `Date.current` in the application time zone, as everywhere on the site. Sorted by `played_on`, then table,
then game number, then id. No pagination: the list is one evening.

Games are not owned by a user (the `judge` field is free text), so every judge sees every game, as on
`/judge/protocols`. The list carries no roles.

```json
{
  "games": [
    {
      "slug": "winter-cup-2026-game-3",
      "competition": { "slug": "winter-cup-2026", "name": "Зимний кубок 2026" },
      "played_on": "2026-12-02",
      "table": 1,
      "game_number": 3,
      "games_total": 10,
      "judge": "Mr. Wolf",
      "result": "in_progress",
      "journal_started": true,
      "writer": { "kind": "web", "user": "Анна", "claimed_at": "2026-12-02T18:01:09.120Z", "you": false }
    }
  ]
}
```

`writer` is `null` when the game never had a writer; a released claim is shown with `released_at` and leads nothing
(see "One writer per game").

### GET /api/v1/games/:slug

```json
{
  "slug": "winter-cup-2026-game-3",
  "competition": { "slug": "winter-cup-2026", "name": "Зимний кубок 2026" },
  "played_on": "2026-12-02",
  "table": 1,
  "game_number": 3,
  "games_total": 10,
  "judge": "Mr. Wolf",
  "result": "in_progress",
  "hide_roles": true,
  "rules_version": 2,
  "seats": [
    { "seat": 1, "player": { "slug": "ivan", "name": "Иван" }, "role_code": "peace", "status": "alive" },
    { "seat": 2, "player": { "slug": "mila", "name": "Мила" }, "role_code": "don", "status": "alive" },
    { "seat": 3, "player": { "slug": "oleg", "name": "Олег" }, "role_code": null, "status": "alive" }
  ],
  "journal_started": false,
  "writer": null,
  "host_state": null
}
```

- `seats`: seated participations only, ordered by seat; an empty seat is absent. This is the same list the web page
  replays on (`Game#live_protocol_players`), plus the player slug.
- `role_code`: `peace`, `sheriff`, `mafia`, `don` or `null`, as entered in the form or written by a `roles` event.
  Always returned to the token, whatever `hide_roles` says: `hide_roles` governs the public overlay only.
- `status`: `alive`, `killed_by_mafia`, `voted_out`, `banned` (the fields the overlay lives on; the journal is the
  truth for the game state).
- `result`: `in_progress`, `peace_victory`, `mafia_victory`, `draw`.
- `rules_version`: see "Rules version".
- `host_state`: the last accepted host state (shape under `PUT host_state`), or `null`.

Seats can still change in the form until the journal starts; after that the form forbids it. The client fetches the
details again right before its first write.

### GET /api/v1/games/:slug/events

```json
{
  "rules_version": 2,
  "result": "in_progress",
  "finishes_count": 0,
  "events": [
    {
      "position": 1,
      "client_id": "9b4e8c1e-5a77-4a8e-9a37-1f0c2d7e8a01",
      "action_id": "6f1d0a52-0c0e-4f43-9c8f-0d1a7e9b2c11",
      "kind": "deal",
      "phase": "deal",
      "day_number": 0,
      "actor_seat": null,
      "target_seats": [7],
      "text": "Отстрел 3-6-9",
      "metadata": { "mode": "dynamic", "shot": 3 },
      "created_at": "2026-12-02T18:04:11.532Z"
    }
  ]
}
```

The whole journal, ordered by `position`. A game has a few hundred events at most, so there is no paging or
incremental read. `position` orders events but is not a revision counter: an undo frees the last position and the next
event reuses it, and a delete from the middle leaves a gap. The client compares journals by `client_id`.

Once the result of a finished game is reset to `in_progress`, its old `game_finished` event is left out of the journal,
as if undone (see "Finished game").

`finishes_count` (gh-1586) grows by one with every finish of the game, by any client or in the protocol form; a reset of
the result keeps it. Finishes from before the field existed are not counted, so a finished game may have 0: the client
only compares the number for equality and never reads it as "finished" or "not finished". It stores it with the journal and sends it with its batches (see
"Finishing the game" under `POST events`). Only this response gives it: a client that learned the number without the
journal could not tell that the game was finished and reset without it.

The response carries an `ETag`; `If-None-Match` with the current one answers 304. A client polling in read-only mode
should use it. The ETag is a digest of `rules_version`, `result`, `finishes_count` and the `client_id`s in position
order; after a 304 the client's `finishes_count` is still current. It is not built from the event count, the last
position or `updated_at`: an undo followed by a new event keeps the count and the last position, and the ETag must still
change. Events are never edited, so their `client_id`s and order are enough.

### POST /api/v1/games/:slug/events

Request:

```json
{
  "rules_version": 2,
  "finishes_count": 0,
  "events": [
    {
      "client_id": "1d7c…", "action_id": "a1b2…",
      "kind": "vote", "phase": "day", "day_number": 1,
      "actor_seat": null, "target_seats": [4], "text": null,
      "metadata": { "voters": [1, 2, 3, 5, 6, 8], "auto": [5, 6, 8] }
    },
    {
      "client_id": "2e8d…", "action_id": "a1b2…",
      "kind": "round_closed", "phase": "day", "day_number": 1,
      "actor_seat": null, "target_seats": [4], "text": null,
      "metadata": { "outcome": "leave", "leaders": [4] }
    },
    {
      "client_id": "3f9e…", "action_id": "a1b2…",
      "kind": "player_left", "phase": "day", "day_number": 1,
      "actor_seat": null, "target_seats": [4], "text": null,
      "metadata": { "reason": "voted" }
    }
  ]
}
```

Response `200`:

```json
{ "saved": ["1d7c…", "2e8d…", "3f9e…"] }
```

Behaviour, the same as `Judge::LiveProtocolEventsController#create` today (gh-1276 extracts it into shared code):

- Under a lock on the game row, events whose `client_id` the game already knows are dropped, duplicates inside the
  batch are dropped, and the rest are saved in array order, each at the next position. A `client_id` is known when an
  event with it exists or when it was deleted by an undo (see "Deleted client ids" under `DELETE actions`).
- Each saved event goes through `SyncProtocolEventService.apply`, so roles, statuses, best move seats and the result
  land in the fields the overlay lives on, and the overlay broadcasts (`nominees`, `shots`, `checks`, `fouls`,
  `participation`) go out after commit, as for the web.
- The batch is atomic: one invalid event rolls back the whole batch.
- `saved` lists every distinct `client_id` of the batch, the ones saved now and the ones the server already knew
  (including deleted ones: for the client they are done, there is nothing left to send).
- `events` must be an array of objects (`422 batch_invalid` otherwise; missing or null `events` is an empty batch).
  `client_id` is compared as text: a numeric id is stored and answered in `saved` as its text.
- A batch holds at most 500 events (`422 batch_too_large`). A client with a longer backlog sends it in order, in
  several requests.
- The order inside a batch and across batches is the client's order. The client sends one request at a time per
  game, like the web send queue, and does not start the next until the previous one is answered.

**Finishing the game** is a `game_finished` event in a batch, the way the web's «Завершить игру» works: the event
writes `games.result` and reveals the roles on the overlay. There is no separate finish endpoint (see Decisions).

**An outdated finish** (gh-1586). A finish may reach the server late, after the game was finished elsewhere and its result
reset to `in_progress`; saved then, it would finish the game again. The optional top-level `finishes_count` prevents it:

- The client sends the `finishes_count` of the last journal it had read when the host made the events. It is stored in
  the queue with them, not filled in when the request is sent: a number read later would make an old finish look new.
- A `game_finished` the server does not know yet, sent with a number other than the game's current one, is refused with
  `409 finish_outdated`. The batch is atomic, so nothing of it is saved and the game is not claimed.
- On `finish_outdated` the client reads the journal, drops the finish from its queue and does not send it again with the
  new number. The other events of the batch were not refused for themselves and may be sent without it. If the game is
  over after all, the host finishes it again, with the `finishes_count` just read.
- The client's own finish counts too, so after a reset it needs a journal read before its next finish.
- The number matters for `game_finished` only: a batch without one is saved whatever number it carries.
- A missing or `null` `finishes_count` means no check, as before this field: a MafHost version that does not send it
  works as it did. Otherwise it is an integer ≥ 0, or its decimal digits as text; anything else is
  `422 invalid_parameter`, in a batch without a finish too.
- The field does not bump `rules_version`: it is optional, and the rules and the events stay the same.

### DELETE /api/v1/games/:slug/actions/:action_id

Removes every event of the action, last first, reverting each through `SyncProtocolEventService.revert`; overlay
broadcasts as for a write. `Ctrl+Z` on the web is this call with the last action.

- `204`: deleted, or no event has this `action_id` (so a retry after a lost response succeeds).
- `409 game_finished`: the game is finished and the action exists.
- `409 writer_conflict`: see "One writer per game".
- `422 action_not_removable`: the action is neither the last one nor made only of events later events do not depend
  on. The rule is `GameProtocolEvent.removable_group?`: the group holds the last event by position, or every event is
  one of `suspect`, `red`, `team`, `check_request`, `claim`, `shown_check`, `note`, `will`, `best_move`, or a
  `nominate` of a day that has no `vote` yet.
- `422 action_not_removable` with `details.reason: "game_finished"` is no longer sent (gh-1568). An action that holds a
  `game_finished` event is `409 game_finished` while the game is finished; once the result is reset to `in_progress`,
  it is deleted like any other (`204`).

**Deleted client ids.** Deleted events are destroyed, so without a trace a late duplicate of the `POST` that wrote them
would write them again: the client posts A, times out, retries as A' (saved), undoes the action, and then the original
A, still queued at the proxy or in Puma, is processed and re-inserts the undone events. "One request in flight" does
not help, because the client counts A as answered by A'. So the delete records the `client_id` of every deleted event
in a per-game tombstone table (`game_protocol_tombstones`: `game_id`, `client_id`, `action_id`, `deleted_at`, unique
on `game_id` + `client_id`), in the same transaction. The batch write treats a tombstoned `client_id` as known: it is
dropped, listed in `saved`, and counts for "nothing new". Tombstones live as long as the game. A redo after an undo is
a new judge action with new ids (`machine.js` always draws fresh ones), so it is never blocked by a tombstone. The web
controller shares this logic (gh-1276), so the same hole closes for the web send queue.

### POST /api/v1/games/:slug/writer and DELETE

See "One writer per game".

### PUT /api/v1/games/:slug/host_state

See "Host state".

## Event contract

The API accepts and returns exactly the `game_protocol_events` shape `machine.js` produces. MafHost's Kotlin port
emits the same events for the same judge actions; the conformance fixtures (gh-1278) pin that down.

### Fields

| Field | Type | Rule |
|---|---|---|
| `client_id` | string, ≤ 64 chars (new check, gh-1276) | Required. Unique per game. A random UUID per event; the idempotency key. |
| `action_id` | string, ≤ 64 chars (new check, gh-1276) | Required. Shared by all events of one judge action, including the consequences the rules add (auto votes, `night_closed`, `vote_skipped`…). The unit of undo. |
| `kind` | string | One of the kinds below. |
| `phase` | string | `deal`, `day` or `night`: the stage the game was in when the event was written. |
| `day_number` | integer ≥ 0 | The day being played. The night after day N carries N, so the first night (`Ночь 1`) is 0. |
| `actor_seat` | integer 1..10 or null | Who acted, per kind. |
| `target_seats` | array of integers 1..10 | Per kind; `[]` when none. |
| `text` | string or null | Free text where the kind has one. |
| `metadata` | object | Per kind; `{}` when none. |

The server sets `position` and `created_at`; values sent for them are ignored.

The same `client_id` with different content is a client bug. The server does not compare: a known `client_id` is
"already saved" whatever the body says.

### Kinds

Written by `machine.js` (`write()`), checked by `GameProtocolEvent`. "Server checks" lists what a write is refused
for (422); everything else is the client's rules.

| Kind | Phase | `actor_seat` | `target_seats` | `text` | `metadata` | Server checks |
|---|---|---|---|---|---|---|
| `deal` | deal | null | `[]` or the seat to open as sheriff | deal text or null | `{mode: "static"\|"dynamic"\|null, shot: seat\|null}` | |
| `roles` | deal | null | `[]` | null | `{roles: {"1": "peace", …}, previous_roles: {"1": null, …}}` | `roles` is an object |
| `speaker` | day | the new speaker, or null to start the vote | `[]` | null | `{}` | |
| `suspect`, `red`, `team`, `check_request` | day | who said it | the seats named | null | `{speech_seat}` | |
| `claim` | day | who claimed | `[]` | null | `{role: "sheriff"\|"don", speech_seat}` | actor present, `speech_seat` a seat, role valid |
| `shown_check` | day | who shows the check | one seat, not the actor | null | `{result: "red"\|"black"\|"sheriff"\|"not_sheriff", speech_seat}` | all of these |
| `nominate` | day | the speaker | `[seat]` | null | `{}` | |
| `nomination_cancelled` | day | the speaker | `[seat]` | null | `{}` | |
| `note` | day | the speaker or null | `[]` | the note | `{}` | |
| `vote` | day | null | `[candidate]`, or all candidates for a lift vote | null | `{voters: [...], auto: [...], lift?: true}` | |
| `round_closed` | day | null | the leaders | null | `{outcome: "leave"\|"repeat"\|"lift"\|"none", leaders, reason?: "five_or_ten_zero"\|"three_of_nine"\|"over_half"}` | |
| `vote_skipped` | day | null | `[]` | null | `{reason: "cancelled"\|"no_candidates"\|"single_candidate_zero"}` | |
| `round_cancelled` | day | null | `[]` | null | `{}` | |
| `shot` | night | null | `[seat]` | null | `{}` | |
| `miss_shot` | night | the shooter | `[seat]` or `[]` | null | `{miss: "no_shot"\|"tactical"\|null}` | |
| `don_check` | night | the don | `[seat]` or `[]` (no check) | null | `{result: "sheriff"\|"not_sheriff"}`, `{result: null}` with no target | result matches target |
| `sheriff_check` | night | the sheriff | `[seat]` or `[]` | null | `{result: "red"\|"black"}`, `{result: null}` with no target | result matches target |
| `night_closed` | night | null | `[]` | null | `{}` | |
| `best_move` | day | the leaving player | 3 seats, or `[]` when declined | null | `{no_points?: true}` (only for the first-night victim, rules version 2) | accepted only in the `best_move` stage, else `wrong_stage` (rules version 2; see "The judge's rulings" in the conformance `README.md`) |
| `will` | day | the leaving player | `[]` | optional text | `{sheriff: seat\|null, wheel: seat\|null, red: [...], black: [...]}` | no seat is the actor, red ∩ black empty, text needed when nothing is named |
| `leaving_closed` | day | the leaving player | `[]` | null | `{}` | |
| `foul`, `tech` | any but deal | null | `[seat]` | null | `{}` | exactly one seat |
| `sanction_cancelled` | any but deal | null | `[seat]` | null | `{sanction: "foul"\|"tech"}` | one seat, sanction valid |
| `player_left` | any but deal | null | `[seat]` | null | `{reason: "killed"\|"voted"\|"removed", sanction?: "foul"\|"tech"}` | reason valid, target present |
| `player_restored` | any but deal | null | `[seat]` | null | `{}` | target present |
| `game_finished` | any but deal | null | `[]` | null | `{result: "peace_victory"\|"mafia_victory"\|"draw"}` | result valid |

"Any but deal" is what `machine.js` allows (sanctions, removals and `finishGame` refuse in `DEAL_STAGES`); shots and
vote departures in practice come only at night and by day. The server checks only that `phase` is known, not that it
fits the kind.

Every kind: `client_id` and `action_id` present and at most 64 characters (the length is a new check, gh-1276; the
columns are unbounded today), `client_id` unique in the game, `kind` and `phase` known, `day_number` a non-negative
integer, `actor_seat` null or a seat, `target_seats` an array of seats, `metadata` an object.

**Server prerequisites (gh-1276).** The shared write path reaches `SyncProtocolEventService#write`, which looks the
seat up with `game_participations.find_by!(seat:)`. Two gaps, harmless while only the web page wrote, become reachable
from any token holder and must be closed by model validations before the API ships, so they answer `422 event_invalid`
with field errors instead of a bare `RecordNotFound` or a wrong write:

- `best_move` with `actor_seat: null` matches an unseated participation (`seat` nil) and writes `best_move_seats` on
  it. New check: `best_move` requires `actor_seat` (`actor_seat: ["blank"]`).
- A `roles` key, a `player_left` / `player_restored` target, or a `best_move` actor on an empty seat raises
  `RecordNotFound`. New check: those seats must be seated in the game (`metadata: ["not_seated"]`,
  `target_seats: ["not_seated"]`, `actor_seat: ["not_seated"]`).
- A `roles` value that is not a role code fails on the foreign key (`InvalidForeignKey`). New check: every value of
  `metadata.roles` is a role code or null (`metadata: ["invalid"]`).

With these, the table above gains "actor required" and "seat occupied" for `best_move`, and "seats occupied" for
`roles`, `player_left` and `player_restored`. Any refusal the shared path still raises outside validation (a
`RecordNotFound` or `InvalidForeignKey` that slips through) is answered `422 event_invalid` with
`errors: {base: ["rejected"]}`, never 500.

Notes for the port, all current behaviour:

- **Deal before roles** (#1267). The zero night is `deal`, then `roles`. A journal written before #1267 has `roles`
  first; replay takes whichever of the two is missing next, so a client must accept both orders.
- **`roles`** lists every seated seat. When the judge types four seats they are don, mafia, mafia, sheriff in that
  order; when the form already has a full set, the event repeats it. `previous_roles` is what undo writes back; old
  journals lack it and undo clears the roles.
- **Speech moves** (#1268). `suspect`, `red`, `team`, `check_request`, `claim`, `shown_check` belong to `actor_seat`,
  who may be another living player than the speaker; `metadata.speech_seat` is the speaker whose speech it was made on.
  A `shown_check` is one event per shown seat.
- **Wills** (#1269). Every part is written (`null` / `[]` when not named). A will that is only `text` with none of the
  four keys is an old journal: the client parses the text (`will_parser.js`).
- **Night checks** (#1265). The don and the sheriff check if they were in the game when the night began, so the one
  killed by this night's shot still checks; a removal for a violation takes the check away.
- **Outcomes are explicit.** A departure is always a `player_left` with a reason; a finish is always `game_finished`.
  The server never infers them.
- **Server-side effects** (`SyncProtocolEventService`): `roles` writes `role_code`; `player_left` writes the status
  (`killed_by_mafia`, `voted_out`, `banned`) and, for a kill on night 0, the first killed flag; `player_restored`
  writes `banned` → `alive`; `best_move` writes `best_move_seats`; `game_finished` writes `games.result` and reveals
  the roles on the overlay. Undo reverts each; `game_finished` cannot be undone while the game is finished.

### Rules version

`rules_version` is a positive integer naming the version of the rules and the event contract together.

- It is bumped on any change a second implementation must follow: a kind added or removed, a field or metadata key
  added, removed or reinterpreted, or a change in which events an action produces (the conformance fixtures change).
  A change to the web screen only (texts, layout, keys) does not bump it, and neither does adding or extending a
  conformance fixture for behaviour that did not change.
- It is defined once in Ruby (`GameProtocolEvent::RULES_VERSION`) and once in `machine.js` (`export const
  RULES_VERSION`). The conformance fixtures (gh-1278) carry it in their schema; Vitest checks the JS constant against
  the fixtures and RSpec checks the Ruby one, so a bump that skips a side fails CI. The fixtures and their format live
  in `spec/fixtures/live_protocol/conformance/` (`README.md` there); MafHost copies that folder by tag.
- The server returns it in the game details and the journal. Every API write (`POST events`, `DELETE actions`,
  `PUT host_state`) sends it at the top level of the body (for DELETE, as the `rules_version` query parameter).
- A write with another version is refused with `409 rules_version_mismatch` and `details: {server: 2, client: 1}`,
  unless it is a retry that adds nothing new (see below). A write without it is `422 rules_version_required`.
- The server accepts only the current version (but see open question 1). A client that sees a newer version stops
  writing and asks the host to update the app; it can still read.

The web page is served with the matching `machine.js` and does not send it in this iteration (open questions).

## Idempotency and retries

The client may send any write again until it gets an answer, and must get the same outcome:

| Retried request | First one arrived | Answer |
|---|---|---|
| `POST events` | yes, all events known (saved or deleted since) | `200`, `saved` lists them, even if the game is finished meanwhile, finished and reset (a `game_finished` included), the writer changed or `rules_version` moved on |
| `DELETE actions/:id` | yes | `204` (nothing left with that `action_id`) |
| `POST writer` with `take_over: true` | yes | `200`, the client is the writer |
| `POST writer` with `take_over: false` | yes | `200` while the client is still the writer; `409 writer_conflict` if someone took over in between, which the client must learn anyway |
| `PUT host_state` | yes | `200` with `"applied": false` while the stored state is still the sender's (same writer, `sent_at` not newer); once another writer has stored a state, the retry is judged as a new write (`409 writer_conflict` or `game_finished`), which is harmless because the host state is a last value, not a record |

The rule behind the first row: the game state, the writer and the version only matter when the request would change
something. This is how the web controller already decides "finished" (`save_new_events`), and the API extends it to
the writer and the version.

Client guidance:

- Retry on network errors, timeouts and 5xx, with backoff (the web uses 1 s, 2 s, 5 s, then 5 s).
- 429 `too_many_requests` (see "Rate limit"): wait the `Retry-After` seconds, then send the same request again; it
  is the one 4xx that is retried.
- Never retry another 4xx as is. 401: ask for a new token. 404: stop. 409: see the code. 422: the event is wrong; report
  and drop it from the queue only on the host's decision.
- Keep the queue in durable storage so a crash or reboot loses nothing, as the web keeps it in `localStorage`.
- A client deleting an action that is still unsent drops it from its queue instead of calling the server.

## Errors

| Status | `code` | When | `details` |
|---|---|---|---|
| 401 | `unauthenticated` | missing, malformed, unknown or revoked token | |
| 404 | `not_found` | no access, toggle off, unknown game | |
| 409 | `game_finished` | a write that would change a finished game | `{result}` |
| 409 | `finish_outdated` | a new `game_finished` in a batch whose `finishes_count` is not the game's: the game was finished and its result reset since (see "An outdated finish"); nothing of the batch was saved | |
| 409 | `writer_conflict` | a write from a client that is not the writer | `{writer}` (shape under "One writer per game") |
| 409 | `rules_version_mismatch` | a write with another `rules_version` | `{server, client}` |
| 422 | `event_invalid` | an event failed validation, or the shared write path refused it (see "Server prerequisites"); nothing of the batch was saved | `{client_id, index, errors: {field: [codes]}}`; codes are Rails error types (`blank`, `invalid`, `inclusion`, `too_long`, `taken`) plus `not_seated`; `base: ["rejected"]` for a refusal outside validation |
| 422 | `batch_too_large` | more than 500 events | `{limit: 500}` |
| 422 | `batch_invalid` | `events` is present but not an array (`events must be an array`), or holds an element that is not an object (`events must be an array of objects`); nothing of the batch was saved | |
| 422 | `action_not_removable` | delete of an action later events depend on | `{action_id, reason: "depended_on"}` |
| 422 | `invalid_host_state` | host state fails validation | `{errors}` |
| 422 | `rules_version_required` | write without `rules_version` | |
| 422 | `invalid_parameter` | `GET /api/v1/games` with an unknown `filter` or a `table` that is not a positive decimal integer; `POST events` with a `finishes_count` that is not an integer ≥ 0 | `{parameter}` |
| 400 | `bad_request` | a required parameter is missing or has the wrong shape (message `Missing or malformed parameters`), or the body is not JSON (message `Bad Request`) | |
| 404 | `not_found` | a path, or a known HTTP method on a path, no API route matches (message `Not Found`) | |
| 429 | `too_many_requests` | the address passed the rate limit (see "Rate limit"); the request was not handled | |
| 500 | `internal_server_error` | an exception no API controller rescues (message `Internal Server Error`); the exception is never in the answer | |

The errors outside the API controllers (an unknown path, a body that is not JSON, an unrescued exception) come from
the exceptions app (`config.exceptions_app = routes`): under `/api/` it routes them to `Api::ErrorsController`, which
answers the envelope with the status's standard name as `code` and its reason phrase as `message`, and
`Cache-Control: private, no-store`. Any other status the exceptions app hands over answers the same way, e.g. an HTTP
method Rails does not know (`FOO /api/v1/me`) is `405 method_not_allowed`. Paths outside `/api/` keep the site's HTML
error pages.

Precedence for a write: authentication (401), access and game (404), request shape (`rules_version_required`,
`invalid_parameter` for `finishes_count`, `batch_invalid` for an `events` that is not an array, `batch_too_large`,
`batch_invalid` for an element that is not an object), then, under the game lock: "nothing new" (200 / 204),
`rules_version_mismatch`, finished game, writer, then the events in order, each `finish_outdated` before its
validation. "Nothing new" is:

- a batch: the server already knows every `client_id` in it (saved or tombstoned);
- a delete: no event has the `action_id`;
- a host state: the stored state has the same writer and a `sent_at` not older than the request's (`200`,
  `"applied": false`);
- a writer claim: the sender already is the writer (`200`).

An invalid event example:

```json
{
  "error": {
    "code": "event_invalid",
    "message": "Validation failed: Metadata is invalid",
    "details": { "client_id": "5c1a…", "index": 2, "errors": { "metadata": ["invalid"] } }
  }
}
```

The web endpoint keeps its own body (`{errors: [message]}`) and status codes; only the shared write logic is common.

### Rate limit

In production, Rack::Attack limits every address to 500 requests in a five-minute window (`req/ip` in
`config/initializers/rack_attack.rb`), the API included and counted together with the address's web pages. The
windows are fixed (they start at multiples of five minutes since the epoch), not sliding. A request over the limit
never reaches the API: authentication, access and the game are not checked, and a write is not applied. Under
`/api/` the answer is the envelope with `Retry-After`, the seconds until the window ends, and `Cache-Control: private,
no-store`:

```
HTTP/1.1 429 Too Many Requests
Content-Type: application/json; charset=utf-8
Retry-After: 290
Cache-Control: private, no-store

{ "error": { "code": "too_many_requests", "message": "Too many requests", "details": {} } }
```

Paths outside `/api/` keep rack-attack's plain-text `Retry later` answer, without `Retry-After`. A client polling
every five seconds sends 60 requests a window, well under the limit; several devices behind one address (a club's
Wi-Fi) share it.

## Finished game

- `game_finished` in a batch finishes the game: `games.result` is written, the overlay gets the roles, the game drops
  out of `filter=in_progress`.
- From then on the journal is read-only through the API: a batch with any new event, a delete of an existing action
  and a host state are `409 game_finished`. Retries that change nothing still succeed.
- Undo of `game_finished` is not possible from the API or the web while the game is finished; the result is corrected in
  the protocol form, as today.
- The protocol form and the admin can also reset the result to `in_progress`. The old `game_finished` event then counts
  no more (gh-1568): `GET events` leaves it out, the last action before it is the last one to undo, and the next write
  that changes something deletes it, with a tombstone like any undone event. Its `DELETE` succeeds, and a retry of the
  `POST` that wrote it is answered as saved without finishing the game again. If the result is set again before such a
  write, the event is back in the journal.
- Reading stays available, so MafHost can show the finished protocol.
- The writer claim stays on the record for information but no longer gates anything.

## One writer per game

Only one source writes a game's journal at a time: the web live protocol in one browser, or one MafHost device
(gh-1277).

- **Writer identity.** An API writer is a token (so one device). A web writer is one browser's web session of
  `/judge/protocols/:slug/live`: a random id kept per game in `localStorage`, next to the send queue it owns (details
  in gh-1277). A reload, a tab crash or a browser restart reads the same id back, so the page resumes as the same
  writer and sends its persisted queue normally. Tabs of the same browser share the id, as they already share the
  queue. Clearing the site data drops both the id and the queue. Two tokens of the same user are two writers.
- **Claim.** A write (`POST events`, `DELETE actions`, `PUT host_state`) to a game nobody leads claims it for the
  sender, but only when the sender was the last writer of the game or the game never had one. A released claim stays on
  record (`released_at`) for that purpose. A client that lost the claim therefore cannot win it back by an implicit
  write after the new writer released: its write gets `409 writer_conflict` with the released writer in `details`, and
  it must claim explicitly. The explicit `POST /writer` claims without writing, so MafHost can lock the game when the
  host opens it.
- **Conflict.** A write from anyone but the writer is `409 writer_conflict`, unless it changes nothing (see
  "Idempotency").
- **Take over.** `POST /writer` with `{"take_over": true}` always succeeds for an authorized user and makes the sender
  the writer. There is no automatic expiry: a forgotten claim is ended by taking over.
- **Release.** `DELETE /writer` by the writer clears the claim (`204`); by anyone else it is a no-op (`204`). MafHost
  releases when the host closes the game without finishing it.

`POST /api/v1/games/:slug/writer`:

```json
{ "take_over": false }
```

`200` when the game was free or already the sender's:

```json
{ "writer": { "kind": "api_token", "device": "Pixel 8 стол 1", "user": "Mr. Wolf", "claimed_at": "2026-12-02T18:00:02.004Z", "you": true } }
```

`409` when another writer leads and `take_over` is false:

```json
{
  "error": {
    "code": "writer_conflict",
    "message": "Another writer leads this game",
    "details": { "writer": { "kind": "web", "user": "Анна", "claimed_at": "2026-12-02T17:58:40.000Z", "you": false } }
  }
}
```

`writer.kind` is `api_token` (with `device`, the token's name) or `web`; `user` is the user's display name. `you` is
true when the requesting token is the writer. `released_at` is present (and not null) when the claim on record was
released; such a writer leads nothing.

**After losing the claim.** The queue is discarded only when another writer actually took the game, never because of
a reload or a new page instance (those keep the writer id, see above). The old writer learns it from a
`409 writer_conflict` whose `details.writer` is not itself (`you: false`). Its unsent events were never part of the
journal and the new writer has moved on from the server's journal, so it must not take back and resend blindly: it
stops writing, shows who leads, and if the host takes over again (`POST /writer`, with `take_over: true` while someone
leads, or plain after a release), it reads the journal, replays it and discards its unsent queue (the host redoes what
is missing). The web page does the same in gh-1277.

**Read-only mode.** A client that is not the writer may read the game and the journal. MafHost polls
`GET /events` with `If-None-Match` no more often than every 5 s while it shows a game it does not lead. The web page
that is not the writer gets live updates through a judge-only channel (see "Role and journal safety").

## Host state

MafHost reports what the host is doing; the overlay shows it and switches OBS scenes (gh-1280, gh-1281). It is not
part of the journal and has no effect on the game record.

`PUT /api/v1/games/:slug/host_state`:

```json
{
  "rules_version": 2,
  "phase": "day",
  "timer": { "mode": "speech", "remaining_ms": 42000, "total_ms": 60000, "running": true },
  "speaker_seat": 7,
  "sent_at": "2026-12-02T18:20:31.250Z"
}
```

- `phase`: `deal`, `day`, `night` or `pause` (technical pause). Required.
- `timer`: `null` when no timer is shown, else `mode` (string, 1..32 characters), `remaining_ms` (integer,
  0..`total_ms`), `total_ms` (integer > 0), `running` (boolean). Keys beyond these four are dropped. The overlay labels
  `speech` «Речь», `defence` «Оправдание», `leaving` «Прощальная речь» and `deal` «Договорка»; any other mode (a custom
  timer) shows no mode label (open question 3, decided by the owner).
- `speaker_seat`: integer 1..10, or `null` (owner amendment, open question 4). The seat whose speech it is; the overlay
  highlights that tile while it shows the block and the phase is `day`. Outside `day` the server drops the seat: it
  stores, answers and broadcasts `null`, since at night a seat could be whom the host attends to during a check.
- `sent_at`: the sender's clock at sending, as ISO-8601 text with the time of day (`2026-12-02T18:20:31.250Z`).
  Missing, it is refused with `422 invalid_host_state` and `sent_at: ["blank"]`; any other value (other text, a
  number, a boolean, an object) with `sent_at: ["invalid"]`. Used only to order states from the same writer. The
  server stores the writer with the state; when the stored state has the same writer and a `sent_at` not older than
  the request's, the request is ignored (`200` with `"applied": false`), so a late retry cannot roll the overlay back.
  A state from another writer than the stored one (after a take over) is always applied and replaces the stored
  writer, so a new device whose clock is behind the old one's does not freeze the overlay on the old timer.

Response `200`:

```json
{ "applied": true, "host_state": { "phase": "day", "timer": { "mode": "speech", "remaining_ms": 42000, "total_ms": 60000, "running": true }, "speaker_seat": 7, "sent_at": "2026-12-02T18:20:31.250Z", "received_at": "2026-12-02T18:20:31.410Z" } }
```

- The server stamps `received_at`, keeps the last state per game and broadcasts it on `GameProtocolChannel`:
  `{scope: "host_state", phase, timer, speaker_seat, age_ms}`. The message carries the state stored when it goes out, so
  after two quick reports the last message is never the older state.
- Writer rules apply (it is a write). A finished game refuses it with `409 game_finished`. The overlay hides the block
  once the game is finished, and when the game's `hide_host_state` display setting is on (with the speaker highlight).
- **No cross-device clocks.** The overlay ticks on its own clock. On page load and with each broadcast it gets the
  stored state with `age_ms = now - received_at` computed by the server and subtracts it from `remaining_ms` when
  running. A `sent_at` is only ever compared with an earlier `sent_at` of the same writer, never
  with the server's clock or another device's.
- **No per-tick traffic.** MafHost sends a state on every change (phase, timer start, pause, reset, mode) and, while a
  timer runs or a phase lasts, a heartbeat with the current state every 30 s. The overlay hides the block when the last
  state is older than 90 s, and shows it again with the next state. The numbers are confirmed by the owner (open
  question 9).
- **Safety.** The phase and the timer are what the audience sees in the room anyway; they carry no role, no target and
  no journal content. `speaker_seat` says whose speech it is, which the room hears anyway (open question 4).

## Role and journal safety

`GameProtocolChannel` admits any subscriber while the game is in progress, so it is public. The rules of the live
protocol spec stay and the API adds nothing to it but the host state:

- The journal and roles are returned only over the API, only to an authorized token. They never go to
  `GameProtocolChannel`.
- API writes produce exactly the broadcasts web writes produce, through the same shared code: `nominees`, `shots`,
  `fouls`, `participation` statuses and best move, and `checks` and `role_code` only when `Game#roles_public?`.
  `game_finished` reveals the roles through `BroadcastOverlayRolesService` as today.
- The new broadcast is `{scope: "host_state", phase, timer, speaker_seat, age_ms}`: no role, no target, no journal content.
- The writer claim (who leads, since when) is judge information and never goes to `GameProtocolChannel`. The read-only
  web page (gh-1277) needs live journal and writer updates; they go through a new channel that requires a signed-in
  user with `can_manage_protocols?` and the `live_protocol` toggle, never through `GameProtocolChannel`.
- Every response under `/api/` is `Cache-Control: private, no-store`: the API controllers' reads, writes and errors,
  the errors the exceptions app answers for them (see "Errors") and the 429 of the rate limit. Only the middleware in
  front of the app answers otherwise: the redirect of a plain-HTTP request to HTTPS (`force_ssl`) and the 403 of a host
  not in `config.hosts`, neither of which a client on the right HTTPS host meets.
- Tokens are bearer secrets: the value is shown once, only a digest is stored, they are never logged (filter the
  `Authorization` header and any `token` parameter), and they work only over HTTPS in production.
- Specs prove it: a request spec that a write broadcasts no event, journal or role to `GameProtocolChannel` while
  `hide_roles` is on, and a channel spec that a public subscriber receives no writer or journal message.

## UI approval

This spec defines the API contract only. The visuals belong to the `ux-confirm` issues and need mockups approved by
the owner before they are built:

- gh-1274: the token screen in the profile (create, name, show once, revoke, last used).
- gh-1277: the read-only web live protocol (who leads and since when, live updates, «take over»), and what the web
  shows on `409 writer_conflict`.
- gh-1280: the phase and timer block on the overlay and its `hide_*` display toggle.
- gh-1281: the phase → OBS scene mapping per table and the optional "game finished" scene.
- gh-1279: the help page on running a game from MafHost (tokens, connecting MafHost, claim and take over, offline
  work).

Only the payloads they consume are fixed here: the `writer` object, the `host_state` broadcast, the 409 bodies.

## Delivery

| Issue | What, per this spec |
|---|---|
| gh-1274 | Tokens, `Authorization: Bearer`, the 401/404 table, `last_used_at`, `GET /me`. |
| gh-1275 | `GET /games`, `GET /games/:slug`, `GET /games/:slug/events` (with `rules_version`, `ETag`). |
| gh-1276 | `POST /events`, `DELETE /actions/:id`, finishing through `game_finished`, `rules_version` checks, logic shared with the web controller, the deleted client id tombstones, the "Server prerequisites" validations and the 64-character limit. |
| gh-1277 | Writer claim (implicit and explicit, released claims on record), take over, release, `writer_conflict` on every write endpoint that exists by then, the web writer id in `localStorage`, the judge-only channel, the read-only web page. |
| gh-1278 | Conformance fixtures carrying `rules_version`; Vitest and RSpec checks against the constants. |
| gh-1279 | Help page: tokens, connecting MafHost, claim and take over, offline work. |
| gh-1280 | `PUT /host_state` with `speaker_seat`, storage with its writer, broadcast, overlay block with the speaker's tile highlighted, the `hide_host_state` display setting. Depends on gh-1277 as well as gh-1274: the host state ordering keys on the writer, and a host state write goes through the same writer check (`GameWriterService#claim_for_write!`). |
| gh-1281 | Scene switching from the broadcast phase. |

**Before gh-1277 lands.** gh-1276 ships ahead of the writer claim. Until gh-1277, the write endpoints have no writer
check and no implicit claim, exactly as the web page today: any authorized client may write, and the `writer_conflict`
rows do not apply yet. MafHost must not be used to lead a live game alongside the web page until gh-1277 is deployed.
gh-1277 then adds the writer check to `POST events` and `DELETE actions`, and gh-1280 builds `PUT host_state` with it
from the start.

## Testing

Request specs per endpoint: each row of the auth table; each error code; a retry after a lost response for `POST
events`, `DELETE actions`, `POST writer` and `PUT host_state`, including a retry after the game finished, after its
result was reset, after a take over and after a version bump; a `POST`, a `DELETE` of its action, then a replay of the same `POST` that writes
nothing back; an undo followed by a new event changes the ETag; batch atomicity; ordering inside a batch; the
removable-group rule and deleting a `game_finished` action after a form reset; each "Server prerequisites" refusal as
`event_invalid` (no 500, no write on an unseated participation); a host state from a new writer with an older `sent_at`
is applied; an implicit claim after a take over and release is refused; the broadcasts of an API write equal those of
the same web write. A system spec with two writers (web and API) and a take over, and a web reload that resumes as the
same writer and sends its queue (gh-1277).
Evilution per project rules on the new models, services and controllers (`--spec` to the request specs).

## Decisions

- **URL layout.** `/api/v1/games/:slug/...` with the game slug as the id and sub-resources `events`, `actions`,
  `writer`, `host_state`. The version in the path, not a header, so it is visible in logs and trivial for the client.
- **Batch shape.** `{rules_version, events: [...]}`, the same event objects the web posts; `saved` in the answer.
  Atomic, ordered, at most 500 events, one request in flight per game.
- **Finish is an event**, not an endpoint: the web finishes with a `game_finished` event and the journal must say so;
  a separate endpoint would be a second path to the same write.
- **Delete by action**, as the web: `action_id` is the unit of undo, events are never deleted one by one.
- **Rules version** is one integer for the rules and the event contract together, exact match on write, guarded by the
  conformance fixtures. Reads are never blocked by it.
- **Claim model.** Implicit claim on the first write, explicit claim and take over through `/writer`, no expiry, no
  lease renewal. Writer = token or a browser's web session (id per game in `localStorage`), not user and not page
  instance, so a reload does not lose the queue. An implicit claim only by the last writer; a displaced writer claims
  explicitly.
- **Undo tombstones.** Deleted `client_id`s stay known in a per-game tombstone table, so a late duplicate `POST` cannot
  resurrect undone events. Rejected: soft-deleting events (every journal read, replay and position rule would have to
  skip them).
- **ETag** is a digest of `rules_version`, `result`, `finishes_count` and the ordered `client_id`s. Rejected: count or
  last position (unchanged by undo + new event); a stored journal revision (a column to keep in step with every write path, including
  the form).
- **Outdated finish** (gh-1586). Its own code, not `game_finished`: the game is in progress, so the client drops its
  finish and goes on instead of showing a finished game. The answer does not carry the current `finishes_count`, so a
  client cannot resend the finish with it without reading the journal. Rejected: saving the rest of the batch without the
  finish (a batch is atomic).
- **Status codes.** 409 for "the request is fine but the game's state refuses it" (finished, an outdated finish,
  another writer, another rules version); 422 for "this request is wrong" (invalid event, not removable, too large).
- **Host state** is a single last-value per game with its writer, outside the journal, ordered by `sent_at` within one
  writer and replaced unconditionally on a writer change, with heartbeat-based staleness and overlay-side ticking.
- **Speaker seat outside the day** (gh-1280 review). The server drops it (stores and broadcasts `null`) rather than
  refusing the state with 422: MafHost may keep a selected seat across phases, and the overlay highlights only in the
  day anyway, so dropping keeps the client working while nothing outside the day reaches the public channel.
- **429 in the envelope** (gh-1453). Rack::Attack answers `/api/` throttles with the error envelope and
  `Retry-After`, so the client parses every error one way and knows how long to wait. Rejected: rack-attack's
  plain-text default for the API (a JSON client gets a body it cannot parse and no wait time); a separate, higher
  limit for the API (no client has come near 500 requests a window).

## Open questions

1. **Rules version during a game night.** Exact match means a deploy that bumps the version breaks every MafHost
   mid-game until the app is updated. Accept the previous version for games whose journal started before the bump, or
   simply never deploy a bump on a game night?
2. **Web page and `rules_version`.** A web tab left open across a deploy writes with the old `machine.js`. Should the
   web page send its `RULES_VERSION` too and get the same 409?
3. **Timer modes.** Which values of `timer.mode` does MafHost have (proposal: `deal`, `speech`, `defence`, `leaving`,
   `pause`, `custom`) and which does the overlay label differently? Unknown modes render as a plain timer.
4. **Speaker on the overlay.** Should the host state carry the current speaker's seat so the overlay can highlight
   them? It is public information in the room, but it is new on the overlay and needs a UI decision.
5. **"Game finished" scene trigger** (gh-1281). The overlay learns of the finish from the roles reveal. Is that
   enough, or should `game_finished` also broadcast `{scope: "game", field: "result"}`?
6. **Judge filter.** Games have no owner (`judge` is free text). Is "every judge sees every game" right for MafHost,
   or should the list prefer the games whose `judge` matches the token user's player name?
7. **Creating games from MafHost.** Out of scope now; the form remains the only way. Confirm it is not needed for the
   first MafHost release.
8. **Token scope.** Tokens act as the user with the protocol rule only. Is a narrower scope (API for one table, expiry
   date) wanted?
9. **Staleness numbers.** 30 s heartbeat, 90 s stale, 5 s polling: confirm in gh-1280 / gh-1277.
