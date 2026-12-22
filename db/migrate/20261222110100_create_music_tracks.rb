class CreateMusicTracks < ActiveRecord::Migration[8.1]
  # The stored copy of a followed playlist, one row per track key, including the tracks that left it (gh-1441).
  def change
    create_table :music_tracks do |t|
      t.references :music_playlist, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :key, limit: 81, null: false
      t.string :external_id, limit: 64, null: false
      t.json :item_ids, null: false, default: []
      t.string :artist, null: false
      t.string :title, null: false
      t.integer :duration_ms
      t.string :isrc, limit: 12
      t.string :state, null: false
      t.datetime :state_changed_at, null: false
      t.datetime :first_seen_at, null: false
      t.timestamps
    end

    add_index :music_tracks, [ :music_playlist_id, :key ], unique: true
    add_index :music_tracks, [ :music_playlist_id, :state ]
  end
end
