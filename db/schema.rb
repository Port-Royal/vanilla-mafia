# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2027_01_01_120000) do
  create_table "action_text_rich_texts", force: :cascade do |t|
    t.text "body"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "announcement_dismissals", force: :cascade do |t|
    t.integer "announcement_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["announcement_id"], name: "index_announcement_dismissals_on_announcement_id"
    t.index ["user_id", "announcement_id"], name: "index_announcement_dismissals_on_user_id_and_announcement_id", unique: true
    t.index ["user_id"], name: "index_announcement_dismissals_on_user_id"
  end

  create_table "announcements", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "grant_code"
    t.string "message_en", null: false
    t.text "message_ru", null: false
    t.datetime "updated_at", null: false
    t.string "version", null: false
    t.index ["grant_code"], name: "index_announcements_on_grant_code"
  end

  create_table "api_tokens", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "last_used_at"
    t.string "name", null: false
    t.datetime "revoked_at"
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["token_digest"], name: "index_api_tokens_on_token_digest", unique: true
    t.index ["user_id"], name: "index_api_tokens_on_user_id"
  end

  create_table "awards", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.integer "position"
    t.boolean "staff", default: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.integer "tier", default: 2, null: false
    t.index ["staff"], name: "index_awards_on_staff"
  end

  create_table "breakdown_moves", force: :cascade do |t|
    t.integer "actor_seat", null: false
    t.json "best_move_seats"
    t.integer "breakdown_speech_id"
    t.integer "breakdown_vote_round_id"
    t.string "claimed_color"
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.integer "position", null: false
    t.string "removal_reason"
    t.integer "target_seat"
    t.text "text"
    t.datetime "updated_at", null: false
    t.index ["breakdown_speech_id"], name: "index_breakdown_moves_on_breakdown_speech_id"
    t.index ["breakdown_vote_round_id"], name: "index_breakdown_moves_on_breakdown_vote_round_id"
    t.check_constraint "(breakdown_speech_id IS NULL) <> (breakdown_vote_round_id IS NULL)", name: "breakdown_moves_exactly_one_context"
  end

  create_table "breakdown_night_actions", force: :cascade do |t|
    t.integer "actor_seat"
    t.integer "breakdown_phase_id", null: false
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.boolean "tactical_miss", default: false, null: false
    t.integer "target_seat"
    t.datetime "updated_at", null: false
    t.index ["breakdown_phase_id"], name: "index_breakdown_night_actions_on_breakdown_phase_id"
  end

  create_table "breakdown_phases", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "game_breakdown_id", null: false
    t.integer "killed_seat"
    t.string "night_outcome"
    t.integer "position", null: false
    t.datetime "updated_at", null: false
    t.index ["game_breakdown_id", "position"], name: "index_breakdown_phases_on_game_breakdown_id_and_position", unique: true
    t.index ["game_breakdown_id"], name: "index_breakdown_phases_on_game_breakdown_id"
  end

  create_table "breakdown_seats", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "game_breakdown_id", null: false
    t.string "name"
    t.integer "number", null: false
    t.integer "player_id"
    t.string "role_code"
    t.datetime "updated_at", null: false
    t.index ["game_breakdown_id", "number"], name: "index_breakdown_seats_on_game_breakdown_id_and_number", unique: true
    t.index ["game_breakdown_id"], name: "index_breakdown_seats_on_game_breakdown_id"
    t.index ["player_id"], name: "index_breakdown_seats_on_player_id"
    t.index ["role_code"], name: "index_breakdown_seats_on_role_code"
  end

  create_table "breakdown_speeches", force: :cascade do |t|
    t.integer "breakdown_phase_id", null: false
    t.integer "breakdown_vote_round_id"
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.integer "position", null: false
    t.integer "speaker_seat", null: false
    t.text "summary"
    t.datetime "updated_at", null: false
    t.index ["breakdown_phase_id"], name: "index_breakdown_speeches_on_breakdown_phase_id"
    t.index ["breakdown_vote_round_id"], name: "index_breakdown_speeches_on_breakdown_vote_round_id"
  end

  create_table "breakdown_vote_rounds", force: :cascade do |t|
    t.integer "breakdown_phase_id", null: false
    t.datetime "created_at", null: false
    t.string "kind", null: false
    t.integer "number", null: false
    t.datetime "updated_at", null: false
    t.index ["breakdown_phase_id", "number"], name: "index_breakdown_vote_rounds_on_breakdown_phase_id_and_number", unique: true
    t.index ["breakdown_phase_id"], name: "index_breakdown_vote_rounds_on_breakdown_phase_id"
  end

  create_table "breakdown_votes", force: :cascade do |t|
    t.integer "breakdown_vote_round_id", null: false
    t.integer "candidate_seat"
    t.datetime "created_at", null: false
    t.boolean "for_lift"
    t.datetime "updated_at", null: false
    t.integer "voter_seat", null: false
    t.index ["breakdown_vote_round_id", "voter_seat"], name: "index_breakdown_votes_on_round_and_voter_seat", unique: true
    t.index ["breakdown_vote_round_id"], name: "index_breakdown_votes_on_breakdown_vote_round_id"
  end

  create_table "broadcast_settings", force: :cascade do |t|
    t.integer "active_style_id"
    t.string "city"
    t.string "club_name"
    t.integer "competition_id"
    t.datetime "created_at", null: false
    t.string "season_line"
    t.boolean "singleton", default: true, null: false
    t.string "start_time"
    t.string "telegram"
    t.datetime "updated_at", null: false
    t.index ["active_style_id"], name: "index_broadcast_settings_on_active_style_id"
    t.index ["competition_id"], name: "index_broadcast_settings_on_competition_id"
    t.index ["singleton"], name: "index_broadcast_settings_on_singleton", unique: true
    t.check_constraint "singleton", name: "broadcast_settings_singleton"
  end

  create_table "broadcast_styles", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "fallback", default: false, null: false
    t.string "name", null: false
    t.integer "position"
    t.string "slug", null: false
    t.datetime "updated_at", null: false
    t.index ["fallback"], name: "index_broadcast_styles_on_fallback", unique: true, where: "fallback"
    t.index ["slug"], name: "index_broadcast_styles_on_slug", unique: true
  end

  create_table "competition_videos", force: :cascade do |t|
    t.integer "competition_id", null: false
    t.datetime "created_at", null: false
    t.integer "position"
    t.string "title"
    t.datetime "updated_at", null: false
    t.string "url", null: false
    t.index ["competition_id"], name: "index_competition_videos_on_competition_id"
  end

  create_table "competitions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "ended_on"
    t.boolean "featured", default: false, null: false
    t.string "kind", null: false
    t.string "name", null: false
    t.integer "parent_id"
    t.integer "position"
    t.string "slug", null: false
    t.date "started_on"
    t.datetime "updated_at", null: false
    t.index ["featured"], name: "index_competitions_on_featured"
    t.index ["kind"], name: "index_competitions_on_kind"
    t.index ["parent_id", "ended_on"], name: "index_competitions_on_parent_id_and_ended_on"
    t.index ["parent_id"], name: "index_competitions_on_parent_id"
    t.index ["slug"], name: "index_competitions_on_slug", unique: true
  end

  create_table "documents", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "position", default: 0, null: false
    t.boolean "published", default: false, null: false
    t.string "slug", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.index ["published", "position", "id"], name: "index_documents_on_published_and_position_and_id"
    t.index ["slug"], name: "index_documents_on_slug", unique: true
  end

  create_table "episodes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.integer "duration_seconds"
    t.datetime "published_at"
    t.string "status", default: "draft", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.index ["status", "published_at"], name: "index_episodes_on_status_and_published_at"
  end

  create_table "feature_toggles", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.boolean "enabled", default: false, null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.string "value"
    t.index ["key"], name: "index_feature_toggles_on_key", unique: true
  end

  create_table "game_breakdowns", force: :cascade do |t|
    t.integer "author_id"
    t.text "conclusion"
    t.datetime "created_at", null: false
    t.integer "game_id"
    t.string "judge_name"
    t.text "mafia_acquaintance"
    t.string "manual_result"
    t.date "played_on"
    t.string "roles_mode", default: "open", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "video_url"
    t.index ["author_id"], name: "index_game_breakdowns_on_author_id"
    t.index ["game_id"], name: "index_game_breakdowns_on_game_id"
  end

  create_table "game_host_states", force: :cascade do |t|
    t.integer "game_id", null: false
    t.integer "api_token_id"
    t.string "phase", null: false
    t.json "timer"
    t.integer "speaker_seat"
    t.datetime "sent_at", null: false
    t.datetime "received_at", null: false
    t.index ["api_token_id"], name: "index_game_host_states_on_api_token_id"
    t.index ["game_id"], name: "index_game_host_states_on_game_id", unique: true
  end

  create_table "game_participations", force: :cascade do |t|
    t.decimal "best_move", precision: 5, scale: 2
    t.json "best_move_seats"
    t.datetime "created_at", null: false
    t.boolean "first_shoot", default: false
    t.integer "game_id", null: false
    t.decimal "minus", precision: 5, scale: 2, default: "0.0"
    t.text "notes"
    t.integer "player_id", null: false
    t.decimal "plus", precision: 5, scale: 2, default: "0.0"
    t.string "role_code"
    t.integer "seat"
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["game_id", "player_id"], name: "index_game_participations_on_game_id_and_player_id", unique: true
    t.index ["game_id", "seat"], name: "index_game_participations_on_game_id_and_seat", unique: true
    t.index ["game_id"], name: "index_game_participations_on_game_id"
    t.index ["player_id"], name: "index_game_participations_on_player_id"
    t.index ["status"], name: "index_game_participations_on_status"
  end

  create_table "game_protocol_events", force: :cascade do |t|
    t.string "action_id", null: false
    t.integer "actor_seat"
    t.string "client_id", null: false
    t.datetime "created_at", null: false
    t.integer "day_number", null: false
    t.integer "game_id", null: false
    t.string "kind", null: false
    t.json "metadata", default: {}, null: false
    t.string "phase", null: false
    t.integer "position", null: false
    t.json "target_seats", default: [], null: false
    t.text "text"
    t.datetime "updated_at", null: false
    t.index ["game_id", "action_id"], name: "index_game_protocol_events_on_game_id_and_action_id"
    t.index ["game_id", "client_id"], name: "index_game_protocol_events_on_game_id_and_client_id", unique: true
    t.index ["game_id", "position"], name: "index_game_protocol_events_on_game_id_and_position", unique: true
  end

  create_table "game_protocol_tombstones", force: :cascade do |t|
    t.integer "game_id", null: false
    t.string "client_id", null: false
    t.string "action_id", null: false
    t.datetime "deleted_at", null: false
    t.index ["game_id", "client_id"], name: "index_game_protocol_tombstones_on_game_id_and_client_id", unique: true
  end

  create_table "game_writers", force: :cascade do |t|
    t.integer "game_id", null: false
    t.integer "user_id", null: false
    t.integer "api_token_id"
    t.string "web_id", limit: 64
    t.datetime "claimed_at", null: false
    t.datetime "released_at"
    t.index ["api_token_id"], name: "index_game_writers_on_api_token_id"
    t.index ["game_id"], name: "index_game_writers_on_game_id", unique: true
    t.index ["user_id"], name: "index_game_writers_on_user_id"
  end

  create_table "games", force: :cascade do |t|
    t.integer "competition_id", null: false
    t.datetime "created_at", null: false
    t.integer "game_number", null: false
    t.integer "games_total"
    t.boolean "hide_game_info", default: false, null: false
    t.boolean "hide_roles", default: false, null: false
    t.boolean "hide_table_info", default: false, null: false
    t.string "judge"
    t.string "name"
    t.date "played_on"
    t.string "result", default: "in_progress", null: false
    t.string "slug", null: false
    t.integer "table_number"
    t.datetime "updated_at", null: false
    t.boolean "hide_host_state", default: false, null: false
    t.integer "finishes_count", default: 0, null: false
    t.index "competition_id, COALESCE(played_on, ''), COALESCE(table_number, 0), game_number", name: "index_games_on_competition_day_table_and_number", unique: true
    t.index ["competition_id"], name: "index_games_on_competition_id"
    t.index ["played_on", "game_number"], name: "index_games_on_played_on_and_game_number"
    t.index ["slug"], name: "index_games_on_slug", unique: true
  end

  create_table "grants", force: :cascade do |t|
    t.string "code", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_grants_on_code", unique: true
  end

  create_table "music_changes", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "music_playlist_id", null: false
    t.integer "music_track_id", null: false
    t.string "kind", null: false
    t.string "cause", null: false
    t.datetime "created_at", null: false
    t.index ["music_playlist_id"], name: "index_music_changes_on_music_playlist_id"
    t.index ["music_track_id"], name: "index_music_changes_on_music_track_id"
    t.index ["user_id", "id"], name: "index_music_changes_on_user_id_and_id"
  end

  create_table "music_devices", force: :cascade do |t|
    t.integer "api_token_id", null: false
    t.datetime "inventory_reported_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "fcm_token", limit: 4096
    t.datetime "fcm_token_registered_at"
    t.string "app_version", limit: 32
    t.datetime "last_pushed_at"
    t.datetime "last_reminded_at"
    t.index ["api_token_id"], name: "index_music_devices_on_api_token_id", unique: true
    t.index ["fcm_token"], name: "index_music_devices_on_fcm_token", unique: true
  end

  create_table "music_library_entries", force: :cascade do |t|
    t.integer "music_device_id", null: false
    t.string "key", limit: 81, null: false
    t.index ["music_device_id", "key"], name: "index_music_library_entries_on_music_device_id_and_key", unique: true
  end

  create_table "music_playlists", force: :cascade do |t|
    t.integer "music_source_id", null: false
    t.string "external_id", null: false
    t.string "title", null: false
    t.datetime "followed_at", null: false
    t.datetime "unfollowed_at"
    t.string "state", default: "ok", null: false
    t.datetime "last_synced_at"
    t.datetime "last_read_failed_at"
    t.string "last_read_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "stale_notified_at"
    t.index ["music_source_id", "external_id"], name: "index_music_playlists_on_music_source_id_and_external_id", unique: true
    t.index ["music_source_id"], name: "index_music_playlists_one_followed_per_source", unique: true, where: "unfollowed_at IS NULL"
  end

  create_table "music_removals", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "api_token_id"
    t.integer "music_track_id", null: false
    t.string "client_id", limit: 64, null: false
    t.string "status", default: "pending", null: false
    t.string "outcome"
    t.integer "attempts", default: 0, null: false
    t.datetime "next_attempt_at"
    t.datetime "requested_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["api_token_id"], name: "index_music_removals_on_api_token_id"
    t.index ["music_track_id"], name: "index_music_removals_on_music_track_id"
    t.index ["status", "next_attempt_at"], name: "index_music_removals_on_status_and_next_attempt_at"
    t.index ["user_id", "client_id"], name: "index_music_removals_on_user_id_and_client_id", unique: true
  end

  create_table "music_sources", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "service", null: false
    t.string "account_id", null: false
    t.string "account_name"
    t.text "access_token"
    t.text "refresh_token", null: false
    t.datetime "access_token_expires_at"
    t.string "scopes", null: false
    t.string "state", default: "active", null: false
    t.datetime "state_changed_at", null: false
    t.string "last_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "service"], name: "index_music_sources_on_user_id_and_service", unique: true
  end

  create_table "music_tracks", force: :cascade do |t|
    t.integer "music_playlist_id", null: false
    t.string "key", limit: 81, null: false
    t.string "external_id", limit: 64, null: false
    t.json "item_ids", default: [], null: false
    t.string "artist", null: false
    t.string "title", null: false
    t.integer "duration_ms"
    t.string "isrc", limit: 12
    t.string "state", null: false
    t.datetime "state_changed_at", null: false
    t.datetime "first_seen_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["music_playlist_id", "key"], name: "index_music_tracks_on_music_playlist_id_and_key", unique: true
    t.index ["music_playlist_id", "state"], name: "index_music_tracks_on_music_playlist_id_and_state"
  end

  create_table "news", force: :cascade do |t|
    t.integer "author_id"
    t.integer "competition_id"
    t.datetime "created_at", null: false
    t.integer "game_id"
    t.datetime "published_at"
    t.string "slug", null: false
    t.string "status", default: "draft", null: false
    t.json "telegram_message_keys", default: [], null: false
    t.datetime "telegram_thread_last_message_at"
    t.datetime "telegram_thread_started_at"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "telegram_import_digest"
    t.boolean "editors_notification_pending", default: false, null: false
    t.index ["author_id", "status", "telegram_thread_last_message_at"], name: "index_news_on_author_status_thread"
    t.index ["author_id"], name: "index_news_on_author_id"
    t.index ["competition_id"], name: "index_news_on_competition_id"
    t.index ["game_id"], name: "index_news_on_game_id"
    t.index ["published_at"], name: "index_news_on_published_at"
    t.index ["slug"], name: "index_news_on_slug", unique: true
  end

  create_table "news_player_mentions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "news_id", null: false
    t.integer "player_id", null: false
    t.datetime "updated_at", null: false
    t.index ["news_id", "player_id"], name: "index_news_player_mentions_on_news_id_and_player_id", unique: true
    t.index ["news_id"], name: "index_news_player_mentions_on_news_id"
    t.index ["player_id"], name: "index_news_player_mentions_on_player_id"
  end

  create_table "playback_positions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "episode_id", null: false
    t.float "playback_speed", default: 1.0, null: false
    t.integer "position_seconds", default: 0, null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["episode_id"], name: "index_playback_positions_on_episode_id"
    t.index ["user_id", "episode_id"], name: "index_playback_positions_on_user_id_and_episode_id", unique: true
    t.index ["user_id"], name: "index_playback_positions_on_user_id"
  end

  create_table "player_awards", force: :cascade do |t|
    t.integer "award_id", null: false
    t.integer "competition_id"
    t.datetime "created_at", null: false
    t.integer "player_id", null: false
    t.integer "position"
    t.datetime "updated_at", null: false
    t.index ["award_id"], name: "index_player_awards_on_award_id"
    t.index ["competition_id"], name: "index_player_awards_on_competition_id"
    t.index ["player_id", "award_id", "competition_id"], name: "idx_on_player_id_award_id_competition_id_3f522704bb", unique: true
    t.index ["player_id"], name: "index_player_awards_on_player_id"
  end

  create_table "player_claims", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "dispute", default: false, null: false
    t.integer "disputed_user_id"
    t.text "evidence"
    t.integer "player_id", null: false
    t.text "rejection_reason"
    t.datetime "reviewed_at"
    t.integer "reviewed_by_id"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["disputed_user_id"], name: "index_player_claims_on_disputed_user_id"
    t.index ["player_id"], name: "index_player_claims_on_player_id"
    t.index ["reviewed_by_id"], name: "index_player_claims_on_reviewed_by_id"
    t.index ["status"], name: "index_player_claims_on_status"
    t.index ["user_id", "player_id"], name: "index_player_claims_on_user_id_and_player_id", unique: true
    t.index ["user_id"], name: "index_player_claims_on_user_id"
  end

  create_table "players", force: :cascade do |t|
    t.text "bio"
    t.text "comment"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.integer "position"
    t.string "slug", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_players_on_name", unique: true
    t.index ["slug"], name: "index_players_on_slug", unique: true
  end

  create_table "playlist_episodes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "episode_id", null: false
    t.integer "playlist_id", null: false
    t.integer "position", null: false
    t.datetime "updated_at", null: false
    t.index ["episode_id"], name: "index_playlist_episodes_on_episode_id"
    t.index ["playlist_id", "episode_id"], name: "index_playlist_episodes_on_playlist_id_and_episode_id", unique: true
    t.index ["playlist_id", "position"], name: "index_playlist_episodes_on_playlist_id_and_position", unique: true
    t.index ["playlist_id"], name: "index_playlist_episodes_on_playlist_id"
  end

  create_table "playlists", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
  end

  create_table "podcast_feed_tokens", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "revoked_at"
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["token"], name: "index_podcast_feed_tokens_on_token", unique: true
    t.index ["user_id"], name: "index_podcast_feed_tokens_on_user_id", unique: true
  end

  create_table "podcasts", force: :cascade do |t|
    t.string "author", null: false
    t.string "category"
    t.datetime "created_at", null: false
    t.text "description", null: false
    t.string "language", default: "ru", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
  end

  create_table "roles", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.index ["code"], name: "index_roles_on_code", unique: true
  end

  create_table "taggings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "tag_id", null: false
    t.integer "taggable_id", null: false
    t.string "taggable_type", null: false
    t.datetime "updated_at", null: false
    t.index ["tag_id", "taggable_type", "taggable_id"], name: "index_taggings_on_tag_id_and_taggable_type_and_taggable_id", unique: true
    t.index ["tag_id"], name: "index_taggings_on_tag_id"
    t.index ["taggable_type", "taggable_id"], name: "index_taggings_on_taggable"
  end

  create_table "tags", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_tags_on_name", unique: true
    t.index ["slug"], name: "index_tags_on_slug", unique: true
  end

  create_table "telegram_authors", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "player_id"
    t.integer "telegram_user_id", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.index ["player_id"], name: "index_telegram_authors_on_player_id"
    t.index ["telegram_user_id"], name: "index_telegram_authors_on_telegram_user_id", unique: true
    t.index ["user_id"], name: "index_telegram_authors_on_user_id"
  end

  create_table "user_grants", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "grant_id", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["grant_id"], name: "index_user_grants_on_grant_id"
    t.index ["user_id", "grant_id"], name: "index_user_grants_on_user_id_and_grant_id", unique: true
    t.index ["user_id"], name: "index_user_grants_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "datetime_format", default: "european_24h", null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.integer "failed_attempts", default: 0, null: false
    t.string "locale", default: "ru", null: false
    t.datetime "locked_at"
    t.boolean "notify_on_news_draft", default: true, null: false
    t.integer "player_id"
    t.string "provider"
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.string "stub_source"
    t.string "uid"
    t.string "unlock_token"
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["player_id"], name: "index_users_on_player_id", unique: true
    t.index ["provider", "uid"], name: "index_users_on_provider_and_uid", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["unlock_token"], name: "index_users_on_unlock_token", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "announcement_dismissals", "announcements"
  add_foreign_key "announcement_dismissals", "users"
  add_foreign_key "api_tokens", "users"
  add_foreign_key "breakdown_moves", "breakdown_speeches"
  add_foreign_key "breakdown_moves", "breakdown_vote_rounds"
  add_foreign_key "breakdown_night_actions", "breakdown_phases"
  add_foreign_key "breakdown_phases", "game_breakdowns"
  add_foreign_key "breakdown_seats", "game_breakdowns"
  add_foreign_key "breakdown_seats", "players"
  add_foreign_key "breakdown_seats", "roles", column: "role_code", primary_key: "code"
  add_foreign_key "breakdown_speeches", "breakdown_phases"
  add_foreign_key "breakdown_speeches", "breakdown_vote_rounds"
  add_foreign_key "breakdown_vote_rounds", "breakdown_phases"
  add_foreign_key "breakdown_votes", "breakdown_vote_rounds"
  add_foreign_key "broadcast_settings", "broadcast_styles", column: "active_style_id", on_delete: :nullify
  add_foreign_key "broadcast_settings", "competitions", on_delete: :nullify
  add_foreign_key "competition_videos", "competitions"
  add_foreign_key "competitions", "competitions", column: "parent_id"
  add_foreign_key "game_breakdowns", "games"
  add_foreign_key "game_breakdowns", "users", column: "author_id"
  add_foreign_key "game_host_states", "api_tokens"
  add_foreign_key "game_host_states", "games"
  add_foreign_key "game_participations", "games"
  add_foreign_key "game_participations", "players"
  add_foreign_key "game_participations", "roles", column: "role_code", primary_key: "code"
  add_foreign_key "game_protocol_events", "games"
  add_foreign_key "game_protocol_tombstones", "games"
  add_foreign_key "game_writers", "api_tokens"
  add_foreign_key "game_writers", "games"
  add_foreign_key "game_writers", "users"
  add_foreign_key "games", "competitions"
  add_foreign_key "music_changes", "music_playlists", on_delete: :cascade
  add_foreign_key "music_changes", "music_tracks", on_delete: :cascade
  add_foreign_key "music_changes", "users", on_delete: :cascade
  add_foreign_key "music_devices", "api_tokens", on_delete: :cascade
  add_foreign_key "music_library_entries", "music_devices", on_delete: :cascade
  add_foreign_key "music_playlists", "music_sources", on_delete: :cascade
  add_foreign_key "music_removals", "api_tokens", on_delete: :nullify
  add_foreign_key "music_removals", "music_tracks", on_delete: :cascade
  add_foreign_key "music_removals", "users", on_delete: :cascade
  add_foreign_key "music_sources", "users", on_delete: :cascade
  add_foreign_key "music_tracks", "music_playlists", on_delete: :cascade
  add_foreign_key "news", "competitions"
  add_foreign_key "news", "games"
  add_foreign_key "news", "users", column: "author_id"
  add_foreign_key "news_player_mentions", "news"
  add_foreign_key "news_player_mentions", "players"
  add_foreign_key "playback_positions", "episodes"
  add_foreign_key "playback_positions", "users"
  add_foreign_key "player_awards", "awards"
  add_foreign_key "player_awards", "competitions"
  add_foreign_key "player_awards", "players"
  add_foreign_key "player_claims", "players"
  add_foreign_key "player_claims", "users"
  add_foreign_key "player_claims", "users", column: "disputed_user_id"
  add_foreign_key "player_claims", "users", column: "reviewed_by_id"
  add_foreign_key "playlist_episodes", "episodes"
  add_foreign_key "playlist_episodes", "playlists"
  add_foreign_key "podcast_feed_tokens", "users"
  add_foreign_key "taggings", "tags"
  add_foreign_key "telegram_authors", "players"
  add_foreign_key "telegram_authors", "users"
  add_foreign_key "user_grants", "grants"
  add_foreign_key "user_grants", "users"
  add_foreign_key "users", "players"
end
