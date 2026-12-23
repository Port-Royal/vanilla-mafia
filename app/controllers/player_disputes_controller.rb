# frozen_string_literal: true

class PlayerDisputesController < ApplicationController
  # Errors a resubmit can fix; for the rest, asking to re-attach files would be pointless.
  RESUBMITTABLE_ERRORS = %i[evidence_blank invalid_selfie invalid_documents].freeze

  before_action :authenticate_user!

  def new
    @player = Player.find_by!(slug: params[:player_slug])
  end

  def create
    @player = Player.find_by!(slug: params[:player_slug])
    dispute_params = params.require(:dispute).permit(:evidence, :selfie, documents: [])
    result = DisputePlayerService.call(
      user: current_user,
      player: @player,
      evidence: dispute_params[:evidence],
      selfie: dispute_params[:selfie],
      documents: dispute_params[:documents]
    )

    if result.success
      redirect_to player_path(@player), notice: t("player_disputes.create.pending")
    else
      @evidence = dispute_params[:evidence]
      @error_message = t("player_disputes.create.errors.#{result.error}")
      @ask_to_reattach_files = RESUBMITTABLE_ERRORS.include?(result.error)
      render :new, status: :unprocessable_content
    end
  end
end
