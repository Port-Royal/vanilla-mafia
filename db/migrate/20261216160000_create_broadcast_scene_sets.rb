class CreateBroadcastSceneSets < ActiveRecord::Migration[8.1]
  def change
    create_table :broadcast_scene_sets do |t|
      t.string :name, null: false
      t.string :slug, null: false, index: { unique: true }
      t.string :theme, null: false, index: true
      t.string :competition_kind
      t.references :competition, foreign_key: true
      t.integer :position

      t.timestamps
    end
  end
end
