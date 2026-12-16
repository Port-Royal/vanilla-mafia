class CreateBroadcastStyles < ActiveRecord::Migration[8.1]
  def change
    create_table :broadcast_styles do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.integer :position
      t.boolean :fallback, null: false, default: false

      t.timestamps
    end
    add_index :broadcast_styles, :slug, unique: true
    # At most one style lends its files to the others.
    add_index :broadcast_styles, :fallback, unique: true, where: "fallback"
  end
end
