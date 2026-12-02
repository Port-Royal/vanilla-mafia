# frozen_string_literal: true

class ProfilesController < ApplicationController
  include Pundit::Authorization

  before_action :authenticate_user!
  before_action :ensure_claimed_player

  def edit
    @player = current_user.player
    authorize @player, policy_class: ProfilePolicy
    load_api_tokens
  end

  def update
    @player = current_user.player
    authorize @player, policy_class: ProfilePolicy

    if @player.update(player_params)
      redirect_to player_path(@player), notice: t("profiles.update.success")
    else
      load_api_tokens
      render :edit, status: :unprocessable_content
    end
  end

  private

  def ensure_claimed_player
    return if current_user.claimed_player?

    redirect_to root_path, alert: t("profiles.errors.no_claimed_player")
  end

  # The token panel: active tokens, newest first, and a new token's value handed over by ApiTokensController#create.
  def load_api_tokens
    return unless current_user.live_protocol_access?

    @api_tokens = current_user.api_tokens.active.order(created_at: :desc, id: :desc)
    @new_api_token = flash[:api_token]
    no_store if @new_api_token
  end

  def player_params
    permitted = [ :name, :bio, :photo ]
    permitted << :comment if current_user.admin?
    params.expect(player: permitted)
  end
end
