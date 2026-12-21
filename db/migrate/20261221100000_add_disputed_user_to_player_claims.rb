class AddDisputedUserToPlayerClaims < ActiveRecord::Migration[8.1]
  # The user who held the player when a dispute was filed: approving the dispute may take the player from that user
  # only (#1425). Nullable: plain claims have no holder, and a holder who deletes their account is cleared.
  def change
    add_reference :player_claims, :disputed_user, foreign_key: { to_table: :users }, index: true
  end
end
