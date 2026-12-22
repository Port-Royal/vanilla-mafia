# frozen_string_literal: true

class ProfilesController < ApplicationController
  include Pundit::Authorization

  before_action :authenticate_user!
  before_action :ensure_claimed_player

  def edit
    @player = current_user.player
    authorize @player, policy_class: ProfilePolicy
    load_music_panel
    load_api_tokens
  end

  def update
    @player = current_user.player
    authorize @player, policy_class: ProfilePolicy

    if @player.update(player_params)
      redirect_to player_path(@player), notice: t("profiles.update.success")
    else
      load_music_panel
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
  # Without access to an API (live protocol or music sync) the panel stays only while active tokens are left, so they
  # can still be revoked; creating needs the access.
  def load_api_tokens
    @can_create_api_tokens = current_user.api_token_access?
    tokens = current_user.api_tokens.active.order(created_at: :desc, id: :desc)
    return unless @can_create_api_tokens || tokens.exists?

    @api_tokens = tokens
    @new_api_token = flash[:api_token]
    no_store if @new_api_token
  end

  def load_music_panel
    @music_panel = Music::ProfilePanel.build(current_user)
  end

  def player_params
    permitted = [ :name, :bio, :photo ]
    permitted << :comment if current_user.admin?
    params.expect(player: permitted)
  end
end
