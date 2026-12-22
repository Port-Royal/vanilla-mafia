class CreateMusicDevices < ActiveRecord::Migration[8.1]
  # One MafHost install, which is one API token: its library inventory here (gh-1442); the push columns come with
  # gh-1443.
  def change
    create_table :music_devices do |t|
      t.references :api_token, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.datetime :inventory_reported_at
      t.timestamps
    end
  end
end
