class BackfillDisputedUserOnPendingDisputes < ActiveRecord::Migration[8.1]
  # Disputes filed before #1425 did not record the holder. A pending one gets the player's current holder, unless that
  # holder's claim to the player was decided after the dispute was filed: they took the player later, so the dispute
  # was not filed against them. Auto-approved claims have no reviewed_at and count from their creation. Those rows,
  # decided disputes and free players stay unset, which ReviewClaimService refuses for a held player.
  # A handover done by hand in Avo leaves no claim row and cannot be detected here.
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
        AND NOT EXISTS (
          SELECT 1 FROM player_claims held
          WHERE held.user_id = users.id
            AND held.player_id = player_claims.player_id
            AND held.status = 'approved'
            AND COALESCE(held.reviewed_at, held.created_at) > player_claims.created_at
        )
    SQL
  end
end
