class AddFinishesCountToGames < ActiveRecord::Migration[8.1]
  # How many times the game left "in progress" since this column exists (gh-1562): a live protocol page tells by it that
  # the game was finished and its result reset behind its back. Earlier finishes need no backfill, as only the
  # difference between two reads counts.
  def change
    add_column :games, :finishes_count, :integer, null: false, default: 0
  end
end
