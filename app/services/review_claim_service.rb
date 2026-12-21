class ReviewClaimService
  def self.approve(claim:, admin:)
    ActiveRecord::Base.transaction do
      claim.lock!
      raise ArgumentError, "claim must be pending" unless claim.pending?

      user = claim.user
      user.lock!
      player = claim.player
      # On SQLite lock! only reloads the row (no FOR UPDATE); the adapter's IMMEDIATE transaction serializes approvals.
      player.lock!

      raise ArgumentError, "user already linked to a different player" if user.player_id.present? && user.player_id != claim.player_id

      # A pending claim only proves the player was free when it was filed: several users can claim the same player
      # while claims wait for review, and the first approval takes it. The rest stay pending, so the admin sees why
      # each one cannot be approved and rejects it explicitly, with a reason. Taking a linked player from its owner is
      # the dispute flow's job, never a plain claim's.
      if player.claimed? && !player.claimed_by?(user)
        raise ArgumentError, I18n.t("player_claims.review.errors.player_already_claimed")
      end

      claim.update!(status: "approved", reviewed_by: admin, reviewed_at: Time.current, rejection_reason: nil)
      user.update!(player: player)
    end
  end

  def self.approve_dispute(claim:, admin:)
    ActiveRecord::Base.transaction do
      claim.lock!
      raise ArgumentError, "claim must be a pending dispute" unless claim.pending? && claim.dispute?

      user = claim.user
      user.lock!
      current_owner = User.find_by(player_id: claim.player_id)
      current_owner.lock! if current_owner
      player = claim.player
      player.lock!

      raise ArgumentError, "user already linked to a different player" if user.player_id.present? && user.player_id != claim.player_id

      # A dispute is evidence against the user who held the player when it was filed. If the player has moved on since
      # (another dispute was approved first, or it changed hands), approving would take it from someone the dispute
      # never named. Like a stale plain claim, the dispute stays pending for the admin to reject with a reason.
      if current_owner && current_owner.id != claim.disputed_user_id
        raise ArgumentError, I18n.t("player_claims.review.errors.holder_changed")
      end

      if current_owner
        current_owner.update!(player: nil)

        original_claim = PlayerClaim.find_by(user: current_owner, player: player, status: "approved")
        original_claim&.update!(status: "rejected", reviewed_by: admin, reviewed_at: Time.current, rejection_reason: "Superseded by approved dispute")
      end

      claim.update!(status: "approved", reviewed_by: admin, reviewed_at: Time.current, rejection_reason: nil)
      user.update!(player: player)
    end
  end

  def self.reject(claim:, admin:, reason:)
    ActiveRecord::Base.transaction do
      claim.lock!
      raise ArgumentError, "claim must be pending" unless claim.pending?

      claim.update!(status: "rejected", reviewed_by: admin, reviewed_at: Time.current, rejection_reason: reason)
    end
  end
end
