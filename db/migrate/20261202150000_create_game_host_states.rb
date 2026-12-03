class CreateGameHostStates < ActiveRecord::Migration[8.1]
  def change
    create_table :game_host_states do |t|
      t.references :game, null: false, foreign_key: true, index: { unique: true }
      t.references :api_token, foreign_key: true
      t.string :phase, null: false
      t.json :timer
      t.integer :speaker_seat
      t.datetime :sent_at, null: false
      t.datetime :received_at, null: false
    end
  end
end
