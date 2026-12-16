class CreateCompetitionVideos < ActiveRecord::Migration[8.1]
  def change
    create_table :competition_videos do |t|
      t.references :competition, null: false, foreign_key: true
      t.string :url, null: false
      t.string :title
      t.integer :position

      t.timestamps
    end
  end
end
