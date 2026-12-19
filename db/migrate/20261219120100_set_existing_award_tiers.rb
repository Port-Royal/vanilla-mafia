# Tiers of the awards already given, as the icons on the site show them: the three awards with gold icons are gold,
# the awards for playing a role well are silver. Every other award, staff awards included, stays regular. Titles are
# matched exactly; one that is missing is skipped. Rolling back leaves the tiers alone: the admin may have changed them
# since, and rolling back AddTierToAwards drops the column anyway.
class SetExistingAwardTiers < ActiveRecord::Migration[8.1]
  # The stored numbers of Award::TIERS, written out so later changes to the model can't change what this did.
  GOLD = 0
  SILVER = 1

  TITLES_BY_TIER = {
    GOLD => [ "Победитель", "Лучший игрок", "Любимый игрок" ],
    SILVER => [ "Самый примерный горожанин", "Самый коварный мафиози", "Самый отважный шериф", "Крёстный отец" ]
  }.freeze

  def up
    TITLES_BY_TIER.each { |tier, titles| execute(update_sql(tier, titles)) }
  end

  def down; end

  def update_sql(tier, titles)
    "UPDATE awards SET tier = #{tier} WHERE title IN (#{titles.map { |title| connection.quote(title) }.join(', ')})"
  end
end
