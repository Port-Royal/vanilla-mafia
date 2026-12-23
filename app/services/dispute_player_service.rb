class DisputePlayerService
  Result = Data.define(:success, :claim, :error)
  ATTACHMENT_ATTRIBUTES = %i[selfie documents].freeze

  def self.call(user:, player:, evidence:, selfie: nil, documents: nil)
    new(user, player, evidence, selfie, documents).call
  end

  def initialize(user, player, evidence, selfie, documents)
    @user = user
    @player = player
    @evidence = evidence
    @selfie = selfie
    @documents = documents
  end

  def call
    return Result.new(success: false, claim: nil, error: :evidence_blank) if @evidence.blank?
    return Result.new(success: false, claim: nil, error: :already_has_player) if @user.claimed_player?
    return Result.new(success: false, claim: nil, error: :player_not_claimed) unless @player.claimed?
    return Result.new(success: false, claim: nil, error: :already_pending) if @user.pending_dispute?
    return Result.new(success: false, claim: nil, error: :dispute_already_exists) if dispute_exists?

    create_dispute
  rescue ActiveRecord::RecordNotUnique
    Result.new(success: false, claim: nil, error: :dispute_already_exists)
  rescue ActiveRecord::RecordInvalid => e
    error = attachment_error(e.record) || error_from_current_state
    Result.new(success: false, claim: nil, error: error)
  end

  private

  def dispute_exists?
    PlayerClaim.exists?(user: @user, player: @player)
  end

  def create_dispute
    claim = ActiveRecord::Base.transaction do
      @user.lock!
      @player.lock!

      return Result.new(success: false, claim: nil, error: :already_has_player) if @user.claimed_player?
      return Result.new(success: false, claim: nil, error: :player_not_claimed) unless @player.claimed?
      return Result.new(success: false, claim: nil, error: :already_pending) if @user.pending_dispute?

      PlayerClaim.create!(
        user: @user,
        player: @player,
        status: "pending",
        dispute: true,
        disputed_user: @player.user,
        evidence: @evidence,
        selfie: @selfie,
        documents: @documents
      )
    end

    DisputeMailer.dispute_filed(claim).deliver_later

    Result.new(success: true, claim: claim, error: nil)
  end

  def attachment_error(claim)
    return unless (claim.errors.attribute_names - ATTACHMENT_ATTRIBUTES).empty?
    return :invalid_selfie if claim.errors.include?(:selfie)

    :invalid_documents if claim.errors.include?(:documents)
  end

  def error_from_current_state
    ActiveRecord::Base.transaction do
      @user.lock!
      @player.lock!

      return :already_has_player if @user.claimed_player?
      return :player_not_claimed unless @player.claimed?

      :dispute_already_exists
    end
  end
end
