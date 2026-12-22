class CreateMusicLibraryEntries < ActiveRecord::Migration[8.1]
  # The track keys a device's library holds, replaced as a whole by PUT inventory; the device's
  # inventory_reported_at dates the set, so the rows have no timestamps.
  def change
    create_table :music_library_entries do |t|
      t.references :music_device, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :key, limit: 81, null: false
    end

    add_index :music_library_entries, [ :music_device_id, :key ], unique: true
  end
end
