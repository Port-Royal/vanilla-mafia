class CreateGameWriters < ActiveRecord::Migration[8.1]
  def change
    create_table :game_writers do |t|
      t.references :game, null: false, foreign_key: true, index: { unique: true }
      t.references :user, null: false, foreign_key: true
      t.references :api_token, foreign_key: true
      t.string :web_id, limit: 64
      t.datetime :claimed_at, null: false
      t.datetime :released_at
    end
  end
end
