class HelpController < ApplicationController
  PAGES = %w[obs-overlay podcast-feed game-breakdown live-protocol mafhost music-sync].freeze

  # A page documenting a feature that is switched off would describe something the reader cannot reach,
  # so it is hidden with the feature, exactly like the menu entry.
  TOGGLED_PAGES = {
    "game-breakdown" => "game_breakdown",
    "live-protocol" => "live_protocol",
    "mafhost" => "live_protocol",
    "music-sync" => "music_sync"
  }.freeze

  helper_method :page_available?

  # For links from other pages, so they never lead to a page that is switched off.
  def self.page_available?(slug)
    toggle_key = TOGGLED_PAGES[slug]
    toggle_key.nil? || FeatureToggle.enabled?(toggle_key)
  end

  def index
    @pages = PAGES.select { |slug| page_available?(slug) }
  end

  # The whitelist check stands alone: show.html.erb renders the partial by slug, and Brakeman only
  # recognises the render path as safe while a bare PAGES.include? guards it.
  def show
    @slug = params[:slug]
    raise ActiveRecord::RecordNotFound unless PAGES.include?(@slug)
    raise ActiveRecord::RecordNotFound unless page_available?(@slug)
  end

  private

  def page_available?(slug)
    self.class.page_available?(slug)
  end
end
