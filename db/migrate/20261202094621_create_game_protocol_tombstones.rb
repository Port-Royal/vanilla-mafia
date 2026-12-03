class CreateGameProtocolTombstones < ActiveRecord::Migration[8.1]
  def change
    create_table :game_protocol_tombstones do |t|
      t.references :game, null: false, foreign_key: true, index: false
      t.string :client_id, null: false
      t.string :action_id, null: false
      t.datetime :deleted_at, null: false
    end
    add_index :game_protocol_tombstones, [ :game_id, :client_id ], unique: true
  end
end
