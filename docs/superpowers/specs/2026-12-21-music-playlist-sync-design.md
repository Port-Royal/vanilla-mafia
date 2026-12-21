# Music playlist sync: models, connector interface, MafHost API

- Epic: gh-1437 / vm-ipyo (music playlists for MafHost: playlist diff, inbox and removals)
- This task: gh-1438 / vm-ipyo.1
- Brainstorm: Port-Royal/MafHost#479 (decisions of 2026-12-20)
- Builds on: the MafHost API spec (`2026-12-02-mafhost-api-design.md`) for tokens, the base controller, the error
  envelope and the client retry rules, and the code as of this branch: `Api::V1::BaseController`, `ApiToken`,
  `Telegram::BotDmService`, Solid Queue with `config/recurring.yml`, SQLite
- Status: draft, waiting for the owner's approval

## Why

MafHost plays the music of a game night from its own library: files with trims and gain edits. The host collects the
music in a playlist of a music service (YouTube Music today). Today the round trip is manual: the host notices a new
track in the playlist, downloads it, imports it into MafHost; when a track annoys mid-game and the host deletes it in
the app, they also have to remember to delete it from the playlist, or it comes back next time.

The site closes that loop. It holds the followed playlist as an abstract list of tracks behind a connector per service,
diffs it on a schedule, tells MafHost what changed (API, FCM push, Telegram as the fallback) and removes from the
playlist the tracks the host deleted in the app.

Decisions taken in the brainstorm and not reopened here:

- the site holds the playlist as tracks (artist, title, duration, ISRC, per-service id) behind a connector: read the
  playlist, remove a track. YouTube Music first (YouTube Data API), Spotify later if the host moves there;
- OAuth tokens of the music service live on the server only;
- **audio never passes through the site.** The host downloads on the PC (yt-dlp, later spotDL) into
  `OneDrive\Apps\MafHost` with the source id in the file name; MafHost imports from OneDrive through Microsoft Graph;
- track identity is `source:id` (`youtube:<videoId>`, `spotify:<id>`);
- MafHost shows new and gone tracks in an inbox, with remove / keep actions; nothing is removed silently;
- removals made offline go through MafHost's persistent outbound queue (T16.1.4);
- notifications: FCM data push, deferred by the app while a game runs; Telegram DM as the fallback;
- a single user for now: the OAuth apps stay unverified, in "In production" status.

This document is the contract the MafHost architecture task (T17.1.1) designs against. It fixes behaviour and
payloads; the visible parts are decided in the `ux-confirm` issue listed under "UI approval".

## Goals

- A judge connects a YouTube account on the site and picks the playlist MafHost follows.
- A recurring job keeps a stored copy of that playlist and records every track that appeared or disappeared, in order,
  behind a cursor.
- MafHost reads the current playlist once, then only the changes since its cursor.
- MafHost reports which tracks its library has; the site answers which ones still wait for download and reminds the
  host about them.
- MafHost asks the site to remove a track from the playlist; a retry never removes twice and never fails because the
  first one worked.
- MafHost learns about changes without polling all the time: FCM push, Telegram when push is not possible.
- Adding a second service (Spotify) means writing one connector class, nothing else.

## Non-goals

- Audio. The site never downloads, stores, streams or proxies audio, and never hands out download links beyond the
  public track URL.
- Writing to the playlist other than removing a track: no adding, reordering, creating playlists.
- Several followed playlists per service, or merging playlists. One followed playlist per connected service.
- Matching tracks across services. ISRC is carried as a hint for MafHost, the site never merges two keys.
- Apple Music. It appears only as the example of a service that cannot remove (capability flags).
- A public API or public pages. Everything is judge-only.
- MafHost's side: the inbox, the OneDrive import, the file-name convention, the deleted-track memory, deferring
  notifications during a game. The spec names them only where the contract depends on them.

## Access

The feature is for judges, as the rest of the MafHost API:

`user.can_manage_protocols? && FeatureToggle.enabled?("music_sync")`

- `User#music_sync_access?` holds the rule; `music_sync` joins `FeatureToggle::KEYS` (off by default, like every key).
- The site pages (connect, pick, disconnect, under the profile) answer `head :not_found` without it, as
  `ApiTokensController` does today. The profile already requires a claimed player (`ProfilesController`), so the music
  section does too.
- The API runs under `Api::V1::Music::BaseController < Api::V1::BaseController`, which keeps token authentication,
  `Cache-Control: private, no-store` and the error envelope, and replaces `require_live_protocol_access!` with
  `require_music_access!` (`skip_before_action` + its own `before_action`). Without access: `404 not_found`, as the
  live protocol endpoints.
- Token creation (`ApiTokensController#require_token_creation_access!`, `ProfilesController`) today needs
  `live_protocol_access?`. It becomes `live_protocol_access? || music_sync_access?`, so music can be turned on without
  the live protocol. A token is still one token: it reaches each API only while the user has that API's access.

Everything is scoped to the token's user: a user sees only their own sources, playlists, tracks, changes and removals.
Another user's data is `404`, the same as nothing.

## Conventions

As in the MafHost API spec: base path `/api/v1/music`, JSON in and out, unknown request fields ignored, times ISO 8601
UTC with milliseconds, durations integer milliseconds, the error envelope
`{ "error": { "code", "message", "details" } }`, `401 unauthenticated` with `WWW-Authenticate: Bearer`, responses
`Cache-Control: private, no-store`. The client retry rules of that spec apply unchanged (retry network errors,
timeouts and 5xx with backoff; never retry a 4xx as is).

## Track identity

A track is named by its **key**, `<service>:<id>`:

| Service | Key | `id` is | Example |
|---|---|---|---|
| YouTube (Music) | `youtube:<videoId>` | the video id, 11 characters `[A-Za-z0-9_-]` | `youtube:dQw4w9WgXcQ` |
| Spotify (later) | `spotify:<trackId>` | the base-62 track id, 22 characters | `spotify:4uLU6hMCjMI75M1A2tKUQC` |

- Format: `\A[a-z][a-z0-9]{1,15}:[A-Za-z0-9_-]{1,64}\z`. Case-sensitive (YouTube ids are). At most 81 characters.
- The key is the only identity, on the site and in MafHost. The same recording on YouTube and on Spotify is two keys.
- The key is what MafHost reads from a file name or tag. The site does not prescribe the file name; it only fixes the
  key format.
- One key appears once per playlist on the site even when the service holds duplicates (YouTube allows the same video
  twice): the duplicates are one track with several playlist item ids (see `item_ids`).

**ISRC** (`isrc`, 12 characters, `[A-Z]{2}[A-Z0-9]{3}[0-9]{7}`, stored upper case without hyphens) is carried when the
service gives it, `null` otherwise. The YouTube Data API does not expose ISRC, so for YouTube it is always `null`;
Spotify gives `external_ids.isrc`. It is a hint, never an identity: one recording can have several ISRCs and many
tracks have none. Its use is MafHost's: when the host moves services, a new `spotify:` track whose ISRC equals the
ISRC tag of a file already in the library can be linked to that file instead of being downloaded again. The site
neither dedupes nor matches by ISRC.

## Data model

Table and class names carry the `Music` prefix: `Playlist` and `PlaylistEpisode` already exist for the podcast. The
issue's `PlaylistTrack` and `PlaylistChange` are `MusicTrack` and `MusicChange` here.

All foreign keys are real (`add_foreign_key`) with the `on_delete` below, and the models declare the matching
`dependent:`. Strings carry explicit limits where the API checks them.

```
users ─┬─< music_sources ──< music_playlists ──< music_tracks ──< music_changes
       │                                                  └────< music_removals
       ├─< music_changes (user_id, for the cursor)
       ├─< music_removals
       └─< api_tokens ──── music_devices ──< music_library_entries
```

### music_sources

A connected account of one service. One per user and service.

| Column | Type | Notes |
|---|---|---|
| `user_id` | integer, not null | FK `users`, on delete cascade |
| `service` | string, not null | `youtube`, later `spotify`; the key prefix |
| `account_id` | string, not null | the service's account id (YouTube channel id), to show which account is connected |
| `account_name` | string | channel / display name, for the profile |
| `access_token` | text | **encrypted** (`encrypts`), non-deterministic |
| `refresh_token` | text, not null | **encrypted**, non-deterministic |
| `access_token_expires_at` | datetime | refresh one minute before |
| `scopes` | string, not null | as granted, space separated |
| `state` | string, not null, default `active` | `active`, `needs_reconnect` |
| `state_changed_at` | datetime, not null | |
| `last_error` | string | last connector error code, for the profile |
| `created_at`, `updated_at` | datetime | |

Indexes: unique `[user_id, service]`.

### music_playlists

A playlist of a source that is or was followed. Keeping unfollowed rows means following a playlist again resumes its
tracks instead of announcing them all as new.

| Column | Type | Notes |
|---|---|---|
| `music_source_id` | integer, not null | FK `music_sources`, on delete cascade |
| `external_id` | string, not null | the service's playlist id (YouTube `PL…`) |
| `title` | string, not null | refreshed on each read |
| `followed_at` | datetime, not null | set on every follow |
| `unfollowed_at` | datetime | `null` while followed |
| `state` | string, not null, default `ok` | `ok`, `missing` (the service says the playlist no longer exists or is no longer accessible) |
| `last_synced_at` | datetime | last successful read and diff |
| `last_read_failed_at` | datetime | |
| `last_read_error` | string | error code of the last failed read |
| `created_at`, `updated_at` | datetime | |

Indexes: unique `[music_source_id, external_id]`; unique partial `[music_source_id] WHERE unfollowed_at IS NULL` (one
followed playlist per source; SQLite supports partial indexes).

### music_tracks

The stored copy of a playlist, one row per key, including the tracks that left it.

| Column | Type | Notes |
|---|---|---|
| `music_playlist_id` | integer, not null | FK `music_playlists`, on delete cascade |
| `key` | string(81), not null | `youtube:dQw4w9WgXcQ` |
| `external_id` | string(64), not null | the part after the colon |
| `item_ids` | json, not null, default `[]` | the service's playlist item ids for this key (YouTube needs them to delete; several when duplicated); empty when gone |
| `artist` | string, not null | see "Connectors" for how YouTube fills it |
| `title` | string, not null | |
| `duration_ms` | integer | `null` until known |
| `isrc` | string(12) | |
| `state` | string, not null | `present`, `unavailable`, `gone` (see "States") |
| `state_changed_at` | datetime, not null | |
| `first_seen_at` | datetime, not null | |
| `created_at`, `updated_at` | datetime | |

Indexes: unique `[music_playlist_id, key]`; `[music_playlist_id, state]`.

### music_changes

The change log and the clients' cursor. Append-only.

| Column | Type | Notes |
|---|---|---|
| `id` | integer primary key | **the cursor**; `AUTOINCREMENT` (Rails' SQLite default), so never reused |
| `user_id` | integer, not null | FK `users`, on delete cascade; denormalized so the cursor query reads one index |
| `music_playlist_id` | integer, not null | FK `music_playlists`, on delete cascade |
| `music_track_id` | integer, not null | FK `music_tracks`, on delete cascade |
| `kind` | string, not null | `added`, `gone` |
| `cause` | string, not null | `playlist` (seen by the diff), `removal` (a removal request of the app took it out) |
| `created_at` | datetime, not null | no `updated_at`: rows are never updated |

Indexes: `[user_id, id]`.

### music_removals

A request of the app to take a track out of the playlist.

| Column | Type | Notes |
|---|---|---|
| `user_id` | integer, not null | FK `users`, on delete cascade |
| `api_token_id` | integer | FK `api_tokens`, on delete nullify: the device that asked, for information |
| `music_track_id` | integer, not null | FK `music_tracks`, on delete cascade |
| `client_id` | string(64), not null | the app's idempotency key |
| `status` | string, not null, default `pending` | `pending`, `done`, `failed` |
| `outcome` | string | for `done`: `removed`, `already_gone`; for `failed`: the error code |
| `attempts` | integer, not null, default 0 | connector calls made |
| `next_attempt_at` | datetime | when `pending`; `null` while waiting for a reconnect |
| `requested_at` | datetime | the app's time of the deletion, as sent; information only |
| `completed_at` | datetime | |
| `created_at`, `updated_at` | datetime | |

Indexes: unique `[user_id, client_id]`; `[status, next_attempt_at]`; `[music_track_id]`.

### music_devices

One MafHost install, which is one API token: its library inventory and its push token.

| Column | Type | Notes |
|---|---|---|
| `api_token_id` | integer, not null | FK `api_tokens`, on delete cascade |
| `inventory_reported_at` | datetime | last `PUT inventory`; `null` = never reported |
| `fcm_token` | string(4096) | `null` = no push for this device (gh-1443) |
| `fcm_token_registered_at` | datetime | |
| `app_version` | string(32) | as sent, for diagnostics |
| `last_pushed_at` | datetime | last change push sent (throttle) |
| `last_reminded_at` | datetime | last missing-tracks reminder sent (throttle) |
| `created_at`, `updated_at` | datetime | |

Indexes: unique `[api_token_id]`; unique `[fcm_token]` (a token re-registered under another API token moves there).

The row exists from the first `PUT inventory` or `PUT device`. A revoked API token keeps its row until the token is
deleted, but `ApiToken.active` gates every use: no pushes, no reminders.

### music_library_entries

The keys a device's library holds, replaced as a whole by `PUT inventory`.

| Column | Type | Notes |
|---|---|---|
| `music_device_id` | integer, not null | FK `music_devices`, on delete cascade |
| `key` | string(81), not null | any well-formed key, also of services not connected |

Indexes: unique `[music_device_id, key]`. No timestamps: the set is replaced together, `inventory_reported_at` dates it.

### Encryption

Active Record encryption is not configured in the app yet. gh-1439 sets it up:

- `bin/rails db:encryption:init`, and the three keys (`primary_key`, `deterministic_key`, `key_derivation_salt`) go
  into `config/credentials.yml.enc` under `active_record_encryption` (the app has one credentials file for all
  environments). Without them the app must refuse to boot in production, like the Telegram initializer does for its
  token.
- Test and development use fixed keys set in `config/environments/test.rb` / `development.rb`
  (`config.active_record.encryption.*`), so specs run without the master key.
- `MusicSource` declares `encrypts :access_token, :refresh_token` and `self.filter_attributes += [...]`, so the tokens
  never show in `inspect`, logs or Avo. Avo does not expose music tables in this epic.
- The filter parameter list already masks `token`, so `fcm_token` and OAuth callback parameters are filtered in logs.

## States

### Source

```
active ──(refresh says invalid_grant, or the service answers 401 after a refresh)──> needs_reconnect
needs_reconnect ──(the judge connects the same service again)──> active
```

- `needs_reconnect`: the diff skips the source, pending removals wait (`next_attempt_at: null`), the API reports the
  state, the user is told once per transition (gh-1443).
- Reconnecting updates the tokens on the same row (same `user_id` + `service`). Connecting another account of the same
  service replaces the account: its playlists are new rows, the old account's playlists stay unfollowed (see "Open
  questions").
- **Disconnect** revokes the refresh token at the service and deletes the source with its playlists, tracks, changes
  and removals (cascade). MafHost is not told: its library stays as it is, and its cursor simply sees no more changes
  (ids are never reused).

### Track

| From | Event | To | Change recorded |
|---|---|---|---|
| (none) | key in a read, item playable | `present` | `added` / `playlist` |
| (none) | key in a read, item not playable | (no row) | none: nothing to download |
| `present` | key missing from a read | `gone` | `gone` / `playlist` |
| `present` | item becomes not playable (private, deleted video) | `unavailable` | none: the host may already have the file |
| `unavailable` | playable again | `present` | none |
| `unavailable` | key missing from a read | `gone` | `gone` / `playlist` |
| `gone` | key in a read again, playable (re-add) | `present` | `added` / `playlist` |
| `present`, `unavailable` | removal done (deleted at the service, or found already gone) | `gone` | `gone` / `removal` |

Metadata (artist, title, duration, ISRC, `item_ids`) is refreshed on each read of a playable item without a change
record. A not-playable item never overwrites known metadata (YouTube names it "Private video").

### Removal

```
pending ──(connector removed it, or it was already gone)──> done
pending ──(permanent error, or retries exhausted)──> failed
pending ──(transient error, rate limit, quota)──> pending (attempts + 1, next_attempt_at later)
pending ──(source needs_reconnect)──> pending (next_attempt_at null; resumes on reconnect)
```

`done` and `failed` are final. A new request for the same key needs a new `client_id`.

## Diff

`Music::SyncPlaylistsJob` runs every 20 minutes from `config/recurring.yml` (production) and enqueues
`Music::SyncPlaylistJob` per followed playlist of an `active` source. One playlist is synced at a time, and never
together with a removal of the same playlist: both jobs use `limits_concurrency to: 1, key: "music_playlist/<id>"`.

`Music::PlaylistDiffService.call(playlist)`:

1. Ask the connector for the whole playlist: `connector.read_playlist(playlist.external_id)` returns a `Snapshot` or
   raises a `Music::Connector` error.
2. **A failed read records nothing.** Any error: set `last_read_failed_at` and `last_read_error`, keep every track as
   it is, return. Then by error class:
   - `Revoked`: the source goes `needs_reconnect`.
   - `PlaylistNotFound`: the playlist goes `missing`; the next read that succeeds puts it back to `ok`.
   - `QuotaExceeded`, `RateLimited`, `Transient`: nothing more; the next scheduled run tries again.
3. **An incomplete read is a failed read.** The connector raises `Transient` (code `incomplete_read`) when the items
   it collected do not match the count the service announced, or a page token loops. An empty playlist that the
   service reports as empty is a real, complete read.
4. In one transaction, apply the table under "States" to every key of the snapshot and to every stored `present` or
   `unavailable` track missing from it, and insert the `music_changes` rows. Within one run, `added` rows come in
   playlist order, then `gone` rows in stored order.
5. Set `title`, `last_synced_at`, clear `last_read_error`, set `state: ok`.
6. After commit, when the run recorded at least one change: enqueue the change notification (gh-1443).

**First read of a followed playlist.** A playlist followed for the first time has no tracks, so its first read records
`added` for every playable track. MafHost treats an `added` for a key its library already has as nothing to do.
Re-following a playlist resumes its stored tracks: the first read diffs against them as usual. Unfollowing records nothing: the
host's library is not touched because the site follows another playlist.

**Duplicates.** Two items with the same key are one track with both item ids. Removing one of them on the service is
not a change (the key is still there).

## Change cursor

- The cursor is `music_changes.id`. SQLite runs one write transaction at a time, so a change with a higher id is never
  visible before one with a lower id: a client that has read up to N never misses a later commit below N. Moving to a
  database with concurrent writers would need a different cursor (see "Open questions").
- The cursor is per user: a client reads its user's changes, across all followed playlists.
- On the wire it is an opaque decimal string (`"1842"`). Clients store and send it back, never compute with it.
- **Retention.** Changes are kept for as long as their playlist exists. The volume is a few rows a week. The contract
  still reserves `410 cursor_expired` so a pruning job can be added later without a new API version.
- `410 cursor_expired` is also the answer to a cursor greater than the user's highest change id ever issued (a
  database restored from a backup, or a cursor of another user). The client then reads the snapshot again.
- Paging: `limit` 1..500, default 200, ordered by id. `next_cursor` is the id of the last change returned, or the
  `since` sent when there is none; `has_more` says whether to ask again right away.

## Connectors

A connector is the only code that talks to a music service. Everything else works on value objects.

```ruby
module Music
  module Connector
    # Registry: one class per service.
    def self.for(source) # => Music::Connector::Base instance
    def self.classes      # => { "youtube" => Music::Connector::Youtube, ... }

    Capabilities = Data.define(:remove, :isrc, :duration)
    PlaylistRef  = Data.define(:external_id, :title, :item_count)
    Item         = Data.define(:key, :external_id, :item_ids, :artist, :title, :duration_ms, :isrc, :playable)
    Snapshot     = Data.define(:external_id, :title, :items, :read_at) # items: complete, in playlist order, one per key
    RemoveResult = Data.define(:outcome, :removed_item_ids)            # outcome: :removed or :already_gone

    class Error < StandardError
      def code = ... # stable snake_case code, stored in last_error / outcome
    end
    class Revoked          < Error; end # token revoked or refresh refused: the source needs reconnect
    class PlaylistNotFound < Error; end # playlist deleted or no longer readable with this account
    class Forbidden        < Error; end # the account may read but not edit the playlist (permanent for removals)
    class QuotaExceeded    < Error; attr_reader :retry_at; end    # daily quota used up; retry_at = next reset
    class RateLimited      < Error; attr_reader :retry_after; end # short-term limit, seconds
    class Transient        < Error; end # network error, timeout, 5xx, incomplete read
    class Unsupported      < Error; end # the service cannot do this (see capabilities)

    class Base
      def self.service      # => "youtube"
      def self.capabilities # => Capabilities

      def initialize(source) # a MusicSource; the connector refreshes and saves its access token itself

      def list_playlists                          # => [PlaylistRef], the account's own playlists, for the pick screen
      def read_playlist(external_id)              # => Snapshot, or raises
      def remove(playlist_external_id, track)     # track: MusicTrack (key, item_ids) => RemoveResult, or raises
    end
  end
end
```

Contract every connector meets (shared examples in its spec, gh-1440):

- `read_playlist` returns every item or raises; it never returns a partial list.
- Items are grouped by key; `item_ids` keeps every service item id of that key.
- `remove` removes every occurrence of the key. An item that is already gone at the service is not an error: the result
  is `:already_gone` when nothing was removed, `:removed` when at least one item was.
- `remove` on a service whose `capabilities.remove` is false raises `Unsupported`; callers check the capability first.
- Token refresh happens inside the connector before a call when `access_token_expires_at` is within a minute, and once
  more after a `401`. A refused refresh (`invalid_grant`) raises `Revoked`.
- HTTP goes through `Net::HTTP` with explicit open and read timeouts (5 s and 15 s), as the Telegram services do, so
  WebMock covers every request in specs. No service SDK gem.

Capability flags:

| Service | `remove` | `isrc` | `duration` |
|---|---|---|---|
| YouTube | yes | no | yes (extra call) |
| Spotify | yes | yes | yes |
| Apple Music (example only, no connector) | no | yes | yes |

### YouTube (gh-1440)

- `list_playlists`: `playlists.list` with `mine=true`, 1 unit per page of 50.
- `read_playlist`: `playlistItems.list` with `part=snippet,contentDetails,status`, `maxResults=50`, 1 unit per page;
  compare the collected count with `pageInfo.totalResults`. Then `videos.list` (`part=contentDetails`, 50 ids per call,
  1 unit) only for videos whose duration is not stored yet; ISO 8601 durations become milliseconds.
- Key `youtube:<contentDetails.videoId>`; `item_ids` are the `playlistItem` ids.
- Artist: `snippet.videoOwnerChannelTitle` with a trailing ` - Topic` dropped (the YouTube Music auto-generated
  channels); title: `snippet.title`. When the title has the form `Artist - Title` and the channel is not a Topic
  channel, the connector splits it. MafHost may edit these in its own library; the site's values are only a label.
- Not playable: `status.privacyStatus` `private`, or the item has no `videoOwnerChannelTitle` (deleted video).
- `remove`: `playlistItems.delete` per item id, **50 units each**. `404 playlistItemNotFound` counts as already gone.
- Errors: `403 quotaExceeded` → `QuotaExceeded` with `retry_at` the next midnight in `America/Los_Angeles` (when the
  quota resets); `403 rateLimitExceeded`, `429` → `RateLimited`; `404 playlistNotFound` → `PlaylistNotFound`;
  `403 playlistItemsNotAccessible` / `forbidden` on delete → `Forbidden`; `5xx`, timeouts, socket errors →
  `Transient`.
- Scope `https://www.googleapis.com/auth/youtube` (read-only is not enough to delete).

**Quota.** The default quota is 10,000 units a day per Google Cloud project. A playlist of 600 tracks costs 12 units a
read; at one read every 20 minutes that is 864 units a day, plus a few `videos.list` calls for new tracks. About 9,000
units stay for removals: some 180 deletes a day, far above what a host removes. The site does not count units itself;
it reacts to `quotaExceeded`. Deletes and reads share the quota, so when it is used up both wait for the reset.

### Spotify (gh-1444, later)

Only if the host moves to Spotify; audio then comes from spotDL on the PC. The Web API gives playlist items with
`external_ids.isrc` and `duration_ms`, and removes by track URI (all occurrences). Spotify apps in development mode
allow only listed users, which suits a single user. The exact endpoints and scopes are checked when the issue starts:
Spotify changes its Web API terms for development-mode apps from time to time.

## API

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/v1/music/playlists` | Followed playlists with their source state and current tracks, and the cursor to read changes from |
| GET | `/api/v1/music/changes` | Changes since a cursor |
| PUT | `/api/v1/music/inventory` | The keys in this device's library; answers the tracks still to download |
| POST | `/api/v1/music/removals` | Ask to remove a track from the playlist (idempotent by `client_id`) |
| GET | `/api/v1/music/removals/:client_id` | Status of a removal |
| PUT | `/api/v1/music/device` | Register or replace this device's FCM token |
| DELETE | `/api/v1/music/device` | Drop this device's FCM token |

**Track object**, everywhere a track appears:

```json
{
  "key": "youtube:dQw4w9WgXcQ",
  "service": "youtube",
  "external_id": "dQw4w9WgXcQ",
  "artist": "Rick Astley",
  "title": "Never Gonna Give You Up",
  "duration_ms": 213000,
  "isrc": null,
  "url": "https://music.youtube.com/watch?v=dQw4w9WgXcQ",
  "state": "present"
}
```

`url` is the public page of the track at the service, for the host's convenience. `state` is the current state, which
can be newer than the change that carries the track.

### GET /api/v1/music/playlists

The snapshot: what MafHost reads on first connection and after `410 cursor_expired`.

```json
{
  "cursor": "1842",
  "playlists": [
    {
      "service": "youtube",
      "external_id": "PLx0sYbCqOb8TBPRdmBHs5Iftvv9TPboYG",
      "title": "Мафия — вечер",
      "url": "https://music.youtube.com/playlist?list=PLx0sYbCqOb8TBPRdmBHs5Iftvv9TPboYG",
      "source": { "account_name": "Mr. Wolf", "state": "active", "can_remove": true },
      "state": "ok",
      "last_synced_at": "2026-12-21T17:40:02.118Z",
      "tracks": [ { "key": "youtube:dQw4w9WgXcQ", "…": "track object" } ]
    }
  ]
}
```

- Followed playlists of the user's sources, any source state. A source with no followed playlist is absent.
- `tracks`: `present` and `unavailable` tracks, in the order they were first seen. No paging: a playlist is hundreds
  of tracks.
- `cursor` and `tracks` are read in one transaction, so reading changes from `cursor` misses nothing and repeats
  nothing. `cursor` is `"0"` when the user has no changes.
- `source.state: needs_reconnect` is what MafHost shows as "reconnect on the site"; the tracks are as of
  `last_synced_at`.

### GET /api/v1/music/changes?since=&limit=

```json
{
  "changes": [
    {
      "cursor": "1843",
      "kind": "added",
      "cause": "playlist",
      "at": "2026-12-21T18:00:03.512Z",
      "playlist": { "service": "youtube", "external_id": "PLx0sYbCqOb8TBPRdmBHs5Iftvv9TPboYG" },
      "track": { "key": "youtube:dQw4w9WgXcQ", "…": "track object" }
    },
    {
      "cursor": "1844",
      "kind": "gone",
      "cause": "removal",
      "at": "2026-12-21T18:02:11.090Z",
      "playlist": { "service": "youtube", "external_id": "PLx0sYbCqOb8TBPRdmBHs5Iftvv9TPboYG" },
      "track": { "key": "youtube:oHg5SJYRHA0", "…": "track object" }
    }
  ],
  "next_cursor": "1844",
  "has_more": false
}
```

- `since`: a cursor from `playlists`, from a previous `next_cursor`, or omitted / empty / `"0"` for every retained
  change. A value that is not a non-negative decimal integer: `422 invalid_parameter` (`{parameter: "since"}`).
- `limit`: 1..500, default 200; otherwise `422 invalid_parameter` (`{parameter: "limit"}`). `since` is checked first.
- A track appears with each change, so one key can show up several times (`added`, `gone`, `added`). The client
  applies changes in order.
- How MafHost reads them (its inbox): `added` for a key without audio → "waiting for audio"; `added` for a key it has →
  nothing. `gone` / `playlist` for a key it has → "gone from the playlist: remove or keep". `gone` / `removal` →
  confirmation of its own removal, nothing to ask.
- With no new changes: `200` with `changes: []`, `next_cursor` equal to `since`, `has_more: false`.

### PUT /api/v1/music/inventory

The whole set of keys in this device's library, replacing the previous one.

```json
{ "keys": ["youtube:dQw4w9WgXcQ", "youtube:oHg5SJYRHA0", "local:7f3a91"] }
```

Response `200`:

```json
{
  "reported": 3,
  "missing": [ { "key": "youtube:9bZkp7q19f0", "…": "track object" } ]
}
```

- `keys`: an array of strings, at most 20,000 (`422 inventory_too_large`, `{limit: 20000}`). Every element must be a
  well-formed key (`422 inventory_invalid`, `{index, key}`, for the first bad one); nothing is stored then.
  Duplicates are dropped. Keys of services the user has not connected are stored as they are.
- `missing`: `present` tracks of the followed playlists whose key is not in the set, in first-seen order. This is
  what the host still has to download. `unavailable` tracks are never missing (there is nothing to download).
- The device row is created on the first call; `inventory_reported_at` is set on every call.
- When to send: after an import, after a deletion in the library, and on start. A retry is harmless (same set, same
  answer).
- Reminders (gh-1443) use the last set reported per device. A device that never reported gets no reminder.

### POST /api/v1/music/removals

```json
{ "client_id": "c0a8f2de-41d7-4b8f-a5b2-5f1f7a3f0c11", "key": "youtube:oHg5SJYRHA0", "requested_at": "2026-12-21T17:55:40.000Z" }
```

One removal per request: the app's outbound queue (T16.1.4) sends items one by one, and each gets its own answer.

| Situation | Status | Body |
|---|---|---|
| New request, track known | `202` | `{removal}`, `status: "pending"`; the removal job is enqueued |
| New request, track already `gone` | `202` | `{removal}`, `status: "done"`, `outcome: "already_gone"`; no connector call, no change recorded |
| Known `client_id` (a retry) | `200` | the stored `{removal}` as it is now, whatever the body says |
| `client_id` missing, empty, longer than 64 characters, or not a string | `422` | `removal_invalid`, `{errors: {client_id: [...]}}` |
| `key` missing or malformed | `422` | `removal_invalid`, `{errors: {key: [...]}}` |
| `key` well formed but not a track of any playlist the user follows | `422` | `unknown_track`, `{key}` |
| The track's service cannot remove | `409` | `removal_not_supported`, `{service}` |

```json
{
  "removal": {
    "client_id": "c0a8f2de-41d7-4b8f-a5b2-5f1f7a3f0c11",
    "key": "youtube:oHg5SJYRHA0",
    "status": "pending",
    "outcome": null,
    "attempts": 0,
    "requested_at": "2026-12-21T17:55:40.000Z",
    "completed_at": null
  }
}
```

- **Idempotency.** `client_id` is unique per user. A known `client_id` is answered from the record before every check
  but authentication and access (as `POST events` does in the MafHost API spec), so a retry after the source was disconnected, the track went
  away or the feature was configured differently still gets `200`. The same `client_id` with another key is a client
  bug; the server does not compare.
- A track of an unfollowed playlist is `unknown_track`: the site no longer follows it.
- A track whose source is `needs_reconnect` is accepted (`202`) and waits; the removal shows `pending` with the source state
  visible in `playlists`.
- Two `client_id`s for the same key are two removals; the second one finds the track gone and ends
  `done` / `already_gone`.
- Client guidance: a 2xx ends the queue item. `422 unknown_track` and `409 removal_not_supported` also end it: the app
  tells the host to remove the track by hand at the service. The app deletes the file from OneDrive itself, without
  waiting for the removal.

**Execution.** `Music::RemoveTrackJob` (same `limits_concurrency` key as the sync of that playlist):

1. Load the removal; stop unless `pending` and `next_attempt_at` is due.
2. Source `needs_reconnect`: set `next_attempt_at: null`, stop.
3. Track already `gone`: `done` / `already_gone`.
4. `connector.remove(playlist.external_id, track)`, `attempts + 1`.
   - `RemoveResult`: in one transaction the track goes `gone` (`item_ids: []`), a `gone` / `removal` change is
     recorded, the removal goes `done` with the result's outcome.
   - `Revoked`: source `needs_reconnect`, removal stays `pending` with `next_attempt_at: null`.
   - `QuotaExceeded`: `next_attempt_at = retry_at`; the attempt does not count towards the limit.
   - `RateLimited`: `next_attempt_at = now + retry_after`.
   - `Transient`: backoff 1 min, 5 min, 30 min, 2 h, 6 h; after the 6th failed attempt `failed` / the error code.
   - `PlaylistNotFound`, `Forbidden`, `Unsupported`: `failed` / the error code at once.
5. A `failed` removal sends the user a Telegram DM naming the track (gh-1443): it has to be removed by hand.

`Music::RetryRemovalsJob` runs every 5 minutes from `config/recurring.yml` and enqueues `RemoveTrackJob` for pending
removals whose `next_attempt_at` is due, so a lost job or a restart never strands a removal. Reconnecting a source sets
`next_attempt_at: now` on its waiting removals.

The removal does not re-read the playlist before deleting: it uses the `item_ids` of the last diff (at most 20 minutes
old). An item id that no longer exists is "already gone"; a copy re-added in between comes back as `added` on the next
diff, which tells the host.

### GET /api/v1/music/removals/:client_id

`200` with `{removal}` as above; `404 not_found` for a `client_id` the user never sent. For the app to show a failed
removal; it is not needed for the normal flow (the `gone` / `removal` change confirms it).

### PUT /api/v1/music/device and DELETE

```json
{ "fcm_token": "eYk3…:APA91b…", "app_version": "1.7.0" }
```

- `200` with `{ "device": { "push": true, "registered_at": "2026-12-21T17:00:00.000Z" } }`. Registering again replaces
  the token (FCM rotates them); the same token sent by another API token moves to that one.
- `fcm_token`: a string of 1..4096 characters, else `422 device_invalid` with `{errors: {fcm_token: [...]}}`.
  `app_version`: optional, at most 32 characters.
- `DELETE` clears the token (`204`, also when there was none). The app calls it on sign-out; revoking the API token on
  the site stops pushes to that device as well.

## Notifications (gh-1443)

### FCM

HTTP v1 API, `POST https://fcm.googleapis.com/v1/projects/<project_id>/messages:send`, authorized by an OAuth access
token of the Firebase service account (scope `https://www.googleapis.com/auth/firebase.messaging`, a JWT signed with
the account's key, cached for its hour). **Data messages only**: no `notification` block, so the app decides what to
show and when (it defers during a game). Every data value is a string, as FCM requires.

Changes, after a diff that recorded changes:

```json
{
  "message": {
    "token": "<fcm_token>",
    "data": { "type": "music_changes", "cursor": "1844", "added": "1", "gone": "1" },
    "android": { "priority": "high", "collapse_key": "music_changes", "ttl": "86400s" }
  }
}
```

Missing tracks reminder:

```json
{ "message": { "token": "<fcm_token>", "data": { "type": "music_missing", "count": "3" },
  "android": { "priority": "normal", "collapse_key": "music_missing", "ttl": "86400s" } } }
```

Source needs reconnect:

```json
{ "message": { "token": "<fcm_token>", "data": { "type": "music_source", "service": "youtube", "state": "needs_reconnect" },
  "android": { "priority": "normal", "collapse_key": "music_source", "ttl": "604800s" } } }
```

The push is only a nudge: it carries counts, never track names, and the app reads `changes` / `playlists` itself.
`added` / `gone` count the changes since the cursor of the last push to that device.

**Answers from FCM.** `404 UNREGISTERED` or `400 INVALID_ARGUMENT` naming the token: drop the device's token, count the
device as not reached. `429`, `5xx`, timeouts: retried by the job (1 min, 5 min), then not reached. `401` / `403`
(server credentials): logged as an error, not reached.

### Throttling

- **Changes**: at most one push per diff run per device (the diff runs every 20 minutes); `collapse_key` keeps only the
  last one on a device that is offline.
- **Missing reminder**: `Music::RemindMissingJob` once a day at 12:00 (application time zone) from
  `config/recurring.yml`; a device with a reported inventory and at least one missing track gets one push, and
  `last_reminded_at` stops a second one within 20 hours (a job retried or run twice).
- **Reconnect**: once per transition to `needs_reconnect`.

### Telegram fallback

`Telegram::BotDmService.call(chat_id:, text:)` to the user's Telegram account, when no active device of the user could
be reached by FCM for that notification (no device, no token, or every send failed).

- The chat id of a private chat with the bot is the Telegram user id: the user's `TelegramAuthor.telegram_user_id`
  (the first by id if several). No `TelegramAuthor`: no fallback, logged.
- The DM reaches the user only if they have started the bot; otherwise the service logs the failure and returns
  false. The help text for the feature says so.
- Texts are Russian, from `ru.yml` (`music.notifications.*`): "В плейлисте «…»: 2 новых трека, 1 удалён", "Ждут
  загрузки: 3 трека", "YouTube отключился: переподключите на сайте", "Не удалось убрать из плейлиста «Artist — Title»:
  удалите вручную".
- Throttle: change DMs at most once per 6 hours per user, summing the changes since the last DM; reminder DMs once a
  day as above; reconnect and failed-removal DMs once per event.

## Setup runbook

One Google Cloud project serves both YouTube and FCM. It is a **new project**, separate from the one whose OAuth
client signs users in (`GOOGLE_CLIENT_ID`, scope `email,profile`), so the sign-in consent screen never asks for or
warns about YouTube access.

1. **Project.** In the Google Cloud console, create a project (for example `vanilla-mafia-music`).
2. **YouTube Data API v3.** APIs & Services → Library → enable "YouTube Data API v3". Quotas shows the 10,000
   units/day default.
3. **OAuth consent screen** (Google Auth Platform → Branding / Audience / Data access):
   - user type **External**; app name, support e-mail, the site's domain as authorized domain, privacy policy link;
   - Data access: add the scope `https://www.googleapis.com/auth/youtube`;
   - Audience: **Publish app** → status **In production**. Do not submit for verification. In "Testing" status Google
     expires refresh tokens after 7 days; in production they do not. An unverified app with a sensitive scope shows
     "Google hasn't verified this app" on consent (Advanced → continue) and is capped at 100 users, both fine for a
     single host.
4. **OAuth client.** Clients → Create → Web application. Authorized redirect URI:
   `https://<APPLICATION_HOST>/profile/music/youtube/callback` (the exact path is fixed in gh-1439), plus
   `http://localhost:3000/profile/music/youtube/callback` for development.
5. **Firebase.** In the Firebase console, add Firebase to the **same** Google Cloud project. Add an Android app with
   MafHost's package name; its `google-services.json` goes to MafHost, not to the site. Cloud Messaging uses the HTTP v1
   API (the legacy API is off).
6. **Service account for FCM.** Project settings → Service accounts → generate a new private key (JSON). The account
   needs the "Firebase Cloud Messaging API Admin" role (the Firebase Admin SDK account has it).
7. **Credentials on the site** (`bin/rails credentials:edit`):

   ```yaml
   active_record_encryption:
     primary_key: …            # from bin/rails db:encryption:init
     deterministic_key: …
     key_derivation_salt: …
   music:
     youtube:
       client_id: …apps.googleusercontent.com
       client_secret: …
     fcm:
       project_id: vanilla-mafia-music
       service_account: |       # the JSON key file, as is
         { "type": "service_account", … }
   ```

   Credentials rather than Kamal env vars: the JSON key is multi-line and the encryption keys belong with the master
   key. A music initializer refuses to boot in production when these keys are missing, as the Telegram initializer
   does for its token.
8. **Turn it on.** Create the `music_sync` toggle (off), deploy, check the connect flow as an admin, then enable it.
9. **Rotate.** A leaked service account key: delete the key in the console, generate a new one, update credentials. A
   leaked OAuth client secret: add a new secret on the client, update credentials, delete the old one; connected
   sources keep working (refresh tokens are bound to the client id, not the secret).

## UI approval

This spec fixes behaviour and payloads only. The visible part belongs to gh-1439 (`ux-confirm`) and needs mockups
approved by the owner before it is built:

- the music section of the profile: connect YouTube, the connected account, the playlist picker, the followed playlist
  with last sync and last error, the "needs reconnect" state, disconnect;
- the Telegram DM texts above are proposals for the same approval.

The profile's API token block becomes visible to users with music access (see "Access"), with no change in its look.

## Delivery

| Issue | What, per this spec |
|---|---|
| gh-1438 | This spec. |
| gh-1439 | `music_sync` toggle and `User#music_sync_access?`; token creation open to music access; Active Record encryption setup; `music_sources`, `music_playlists`; Google OAuth connect (code flow, `access_type=offline`, `prompt=consent`, `state` checked against the session), token refresh, disconnect with revoke; `Music::Connector` base, registry, value objects, errors, and the YouTube `list_playlists` for the picker; the profile UI after mockup approval. |
| gh-1440 | `Music::Connector::Youtube#read_playlist` and `#remove`, YouTube error mapping, the shared connector examples, WebMock-recorded responses. |
| gh-1441 | `music_tracks`, `music_changes`; `Music::PlaylistDiffService`; `Music::SyncPlaylistsJob` / `SyncPlaylistJob` every 20 minutes in `config/recurring.yml`; source `needs_reconnect` and playlist `missing` transitions. |
| gh-1442 | `Api::V1::Music::BaseController`; `GET playlists`, `GET changes`, `PUT inventory`, `POST removals`, `GET removals/:client_id`; `music_removals`, `music_devices` (inventory columns), `music_library_entries`; `Music::RemoveTrackJob`, `Music::RetryRemovalsJob`. |
| gh-1443 | `PUT` / `DELETE device`, the push columns of `music_devices`; the FCM sender (service account JWT, HTTP v1), payloads, token drop on `UNREGISTERED`; throttling; `Music::RemindMissingJob`; the Telegram fallback and the reconnect and failed-removal DMs. |
| gh-1444 | `Music::Connector::Spotify` (later, only if the host moves to Spotify). |

## Testing

- Models: validations, the partial unique index (one followed playlist per source), the key and ISRC formats,
  encryption (the stored column is not the token), cascade and nullify on delete.
- Connector: the shared examples (complete read or error, grouping duplicates, `already_gone`, `Unsupported` when the
  capability is off, refresh then `Revoked`) run against every connector; YouTube with recorded responses for paging,
  a count mismatch, private and deleted videos, each error mapping and the quota reset time.
- Diff: add, gone, re-add, unchanged playlist (no change rows), unavailable and back, duplicates, first read of a new
  playlist, re-follow, failed read (nothing recorded, error stored), incomplete read, revoked source.
- API, request specs: each row of the access rules (no token, revoked token, no grant, toggle off, another user's
  data); cursor paging (`limit`, `has_more`, `next_cursor` echo), `410` for a cursor above the highest; snapshot and
  cursor consistency; inventory replace, `missing`, limits and invalid keys; removal: new, retry with the same
  `client_id` (also after a disconnect), already gone, unknown track, unfollowed playlist, not supported, invalid
  `client_id`; device register, move between tokens, delete.
- Jobs: removal success records the `gone` / `removal` change; each error path of the removal and its retry schedule;
  quota does not count an attempt; reconnect resumes waiting removals; the sweeper picks only due removals.
- Notifications: payloads, token drop, throttles, fallback when no device is reachable, no fallback without a
  `TelegramAuthor`.
- Evilution per project rules on the new models, services, jobs and controllers (`--spec` to the request specs for
  controllers).

## Decisions

- **`Music` prefix for models and tables.** `Playlist` and `PlaylistEpisode` already belong to the podcast. Rejected:
  a `Music::` namespace for models (the app has no namespaced Active Record models), reusing `playlists` (unrelated
  meaning).
- **Separate access toggle `music_sync`**, same grant as the live protocol (`can_manage_protocols?`). Rejected: reusing
  `live_protocol` (the two features ship and are switched independently).
- **One followed playlist per source, one source per service per user.** The brainstorm's host follows one playlist.
  The model keeps unfollowed playlists, so a re-follow does not flood the inbox.
- **Track = key per playlist**, duplicates merged with all their item ids; removing removes every occurrence.
- **Unavailable tracks do not produce changes.** A video that goes private stays in the playlist and the host's file is
  still good; asking "gone: remove or keep" for it would be noise. New items that are not playable are not recorded at
  all.
- **A failed or incomplete read records nothing.** A transient error must never look like a mass deletion.
- **A removal records its own `gone` change** (`cause: removal`), so the app gets a confirmation through the same
  cursor and the next diff has nothing to add.
- **Snapshot endpoint `GET playlists`** besides `changes`, so a new install starts from the current state instead of
  replaying history, and so `410 cursor_expired` has a recovery.
- **Cursor = `music_changes.id`**, opaque string on the wire, kept forever for now; `410` reserved for pruning and
  restored databases.
- **Inventory per device (API token), full replacement.** The library lives on the phone; replacing the whole set
  avoids drift between add/remove deltas, and a few thousand keys are small. Rejected: per user (two devices would
  overwrite each other), deltas (a lost request leaves the sets apart forever).
- **One removal per request**, `202` for a new one, `200` for a retry. The app queue sends one item at a time and needs
  one answer per item.
- **Removal retries by a sweeper job** reading `next_attempt_at`, not only by scheduled jobs: quota waits can be a day
  long and must survive restarts.
- **No local quota accounting.** The connector reacts to `quotaExceeded`; at one host's volume the budget is far from
  the limit.
- **A separate Google Cloud project** for YouTube and FCM, not the sign-in one, so the sign-in consent screen stays as
  it is.
- **OAuth code flow in a plain controller with `Net::HTTP`**, no OmniAuth strategy and no Google SDK gem: Devise owns
  the existing `google_oauth2` strategy, and refresh and revoke need hand-written calls anyway.
- **Secrets in Rails credentials**, not Kamal secrets.
- **Data-only FCM messages with counts**, never track names: the app decides when to show them (games) and reads the
  details through the API.

## Open questions

1. **Another account of the same service.** Connecting a different YouTube account replaces the source's tokens and
   account id; the old account's playlist stays unfollowed, without `gone` changes. Should switching accounts instead
   require a disconnect first?
2. **Switching the followed playlist.** Unfollowing records nothing, so the old playlist's tracks stay in MafHost's
   library without an inbox entry. Should the switch record `gone` for them (and flood the inbox), or should
   `playlists` simply show which playlist is followed and leave the rest to the host?
3. **Re-added after removal.** MafHost remembers deleted keys so an import never brings them back. When the host
   re-adds such a track to the playlist on purpose, the site sends `added`: should the app then forget the key, or ask?
   (A MafHost decision; the site's contract is the same either way.)
4. **Liked music.** The followed playlist is an ordinary playlist of the account. Whether YouTube Music's "Liked music"
   list can be read through the Data API is checked in gh-1440; until then it is not offered in the picker.
5. **Artist and title for YouTube.** The connector's split of `Artist - Title` is a heuristic. Is a label good enough,
   or should MafHost rely only on its own tags?
6. **Reminder time.** One reminder a day at 12:00: confirm the hour, and whether it should skip days with a game
   (MafHost defers it anyway).
7. **Telegram fallback throttle.** Six hours for change DMs: confirm.
8. **Help page.** The epic has no help-page issue. Should the setup for the host (connect YouTube, start the bot for
   the fallback, the PC download step) get one, as gh-1279 did for the live protocol?
9. **Another database.** The cursor relies on SQLite's single writer. If the app ever moves to a database with
   concurrent writers, changes need a commit-ordered cursor (for example a sequence assigned under a lock).
