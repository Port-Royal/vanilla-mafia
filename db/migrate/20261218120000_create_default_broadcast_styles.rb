# The club's scenes were meant to ship with the broadcast scenes (#1373), but no style was ever created in production,
# so every scene answered 404. This creates the club's three styles wherever they are missing and puts the winter one on
# air when nothing is; DefaultBroadcastStyles skips whatever an admin has already set up.
class CreateDefaultBroadcastStyles < ActiveRecord::Migration[8.1]
  # Runs the live service and models, not a copy frozen with the migration: DefaultBroadcastStyles must keep working for
  # this to run on a new database. Once production has run it, the body can be emptied instead.
  def up
    DefaultBroadcastStyles.call
  end

  # From here on the styles are the admin's to edit or delete, so rolling back leaves them as they are.
  def down; end
end
