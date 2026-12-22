class CreateMusicPlaylists < ActiveRecord::Migration[8.1]
  # Playlists of a source that are or were followed (gh-1439). Unfollowed rows stay, so following a playlist again
  # resumes its tracks; the partial index allows one followed playlist per source.
  def change
    create_table :music_playlists do |t|
      t.references :music_source, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :external_id, null: false
      t.string :title, null: false
      t.datetime :followed_at, null: false
      t.datetime :unfollowed_at
      t.string :state, null: false, default: "ok"
      t.datetime :last_synced_at
      t.datetime :last_read_failed_at
      t.string :last_read_error
      t.timestamps
    end

    add_index :music_playlists, [ :music_source_id, :external_id ], unique: true
    add_index :music_playlists, :music_source_id, unique: true, where: "unfollowed_at IS NULL",
                                                  name: "index_music_playlists_one_followed_per_source"
  end
end
