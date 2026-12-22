class CreateMusicSources < ActiveRecord::Migration[8.1]
  # A connected account of a music service (gh-1439). One per user and service; the OAuth tokens are encrypted by the
  # model (Active Record encryption), so the columns are text.
  def change
    create_table :music_sources do |t|
      t.references :user, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :service, null: false
      t.string :account_id, null: false
      t.string :account_name
      t.text :access_token
      t.text :refresh_token, null: false
      t.datetime :access_token_expires_at
      t.string :scopes, null: false
      t.string :state, null: false, default: "active"
      t.datetime :state_changed_at, null: false
      t.string :last_error
      t.timestamps
    end

    add_index :music_sources, [ :user_id, :service ], unique: true
  end
end
