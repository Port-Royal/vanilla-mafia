class CreateBroadcastSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :broadcast_settings do |t|
      t.references :active_style, foreign_key: { to_table: :broadcast_styles, on_delete: :nullify }
      t.references :competition, foreign_key: { on_delete: :nullify }
      t.string :start_time
      t.string :club_name
      t.string :city
      t.string :telegram
      t.string :season_line

      t.timestamps
    end
  end
end
