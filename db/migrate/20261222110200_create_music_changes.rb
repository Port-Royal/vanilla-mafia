class CreateMusicChanges < ActiveRecord::Migration[8.1]
  # The append-only change log; its id is the clients' cursor (gh-1441). user_id is denormalized so the cursor query
  # reads one index.
  def change
    create_table :music_changes do |t|
      t.references :user, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :music_playlist, null: false, foreign_key: { on_delete: :cascade }
      t.references :music_track, null: false, foreign_key: { on_delete: :cascade }
      t.string :kind, null: false
      t.string :cause, null: false
      t.datetime :created_at, null: false
    end

    add_index :music_changes, [ :user_id, :id ]
  end
end
