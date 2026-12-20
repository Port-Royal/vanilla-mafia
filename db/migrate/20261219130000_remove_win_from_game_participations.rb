class RemoveWinFromGameParticipations < ActiveRecord::Migration[8.1]
  # Nothing has read `win` since #1391: a win is derived from the game's result and the role (GameParticipation#won?).
  # The stored values were checked against that rule in production before the drop (#1392): the only differences were
  # wins stored as false, never the other way round, so no data is lost that the rule does not give back.
  def change
    remove_column :game_participations, :win, :boolean, default: false
  end
end
