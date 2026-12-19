class AddTierToAwards < ActiveRecord::Migration[8.1]
  # Award#tier: 0 gold, 1 silver, 2 regular. Existing awards start as regular; SetExistingAwardTiers then tiers the
  # gold and silver ones by title.
  def change
    add_column :awards, :tier, :integer, null: false, default: 2
  end
end
