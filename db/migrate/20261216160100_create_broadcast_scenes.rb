class CreateBroadcastScenes < ActiveRecord::Migration[8.1]
  def change
    create_table :broadcast_scenes do |t|
      t.references :broadcast_scene_set, null: false, foreign_key: true, index: false
      t.string :name, null: false
      t.string :slug, null: false
      t.integer :position
      t.text :title
      t.text :subtitle
      t.text :body

      t.timestamps
    end

    add_index :broadcast_scenes, [ :broadcast_scene_set_id, :slug ], unique: true
    add_index :broadcast_scenes, [ :broadcast_scene_set_id, :name ], unique: true
  end
end
