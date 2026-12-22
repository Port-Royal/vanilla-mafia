class CreateMusicRemovals < ActiveRecord::Migration[8.1]
  # A request of the app to take a track out of the playlist. Created here because the diff finishes a pending removal
  # whose key it finds gone (gh-1441); the API and the removal job come with gh-1442.
  def change
    create_table :music_removals do |t|
      t.references :user, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :api_token, foreign_key: { on_delete: :nullify }
      t.references :music_track, null: false, foreign_key: { on_delete: :cascade }
      t.string :client_id, limit: 64, null: false
      t.string :status, null: false, default: "pending"
      t.string :outcome
      t.integer :attempts, null: false, default: 0
      t.datetime :next_attempt_at
      t.datetime :requested_at
      t.datetime :completed_at
      t.timestamps
    end

    add_index :music_removals, [ :user_id, :client_id ], unique: true
    add_index :music_removals, [ :status, :next_attempt_at ]
  end
end
