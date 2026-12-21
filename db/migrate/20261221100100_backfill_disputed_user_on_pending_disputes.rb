class BackfillDisputedUserOnPendingDisputes < ActiveRecord::Migration[8.1]
  # Disputes filed before #1425 did not record the holder. Pending ones get the player's holder as of this migration,
  # the best guess at who they were filed against; decided disputes are history and stay unset.
  def up
    backfill_pending_disputes
  end

  def down
    # Nothing to undo: AddDisputedUserToPlayerClaims drops the column when rolled back further.
  end

  def backfill_pending_disputes
    execute <<~SQL.squish
      UPDATE player_claims
      SET disputed_user_id = users.id
      FROM users
      WHERE users.player_id = player_claims.player_id
        AND player_claims.dispute = TRUE
        AND player_claims.status = 'pending'
        AND player_claims.disputed_user_id IS NULL
    SQL
  end
end
