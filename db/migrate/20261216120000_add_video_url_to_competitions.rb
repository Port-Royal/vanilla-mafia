class AddVideoUrlToCompetitions < ActiveRecord::Migration[8.1]
  def change
    add_column :competitions, :video_url, :string
  end
end
