# The broadcast page for admins: switches the style every scene shows, edits the club's details and the fallback
# competition the scenes print, and previews every scene of the style with the link to paste into OBS. The styles and
# their files are uploaded in Avo.
class Admin::BroadcastSettingsController < ApplicationController
  before_action :authenticate_user!
  before_action :require_admin!

  def show
    @settings = BroadcastSetting.current
    load_page
  end

  # Writes the one row first when there is none yet, so two first saves at once cannot leave two.
  def update
    @settings = BroadcastSetting.instance
    if @settings.update(settings_params)
      redirect_to admin_broadcast_settings_path, notice: t("admin_broadcast.update.success")
    else
      load_page
      render :show, status: :unprocessable_content
    end
  end

  private

  def load_page
    @styles = BroadcastStyle.ordered
    @competitions = Competition.ordered
    # The previews show what is on air, also when a change failed to save.
    @table = BroadcastTable.new(Game::DEFAULT_TABLE)
  end

  def settings_params
    params.expect(broadcast_setting: %i[active_style_id competition_id start_time club_name city telegram season_line
                                        logo telegram_qr remove_logo remove_telegram_qr])
  end

  def require_admin!
    head :not_found unless current_user.admin?
  end
end
