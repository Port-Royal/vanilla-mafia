class AddHideHostStateToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :hide_host_state, :boolean, default: false, null: false
  end
end
