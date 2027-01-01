# The write endpoints of the journal: a write names the rules version it was made with and goes through
# ProtocolJournalService, the code the web live protocol writes with; the service's refusals become the API's errors.
# Messages are English, for logs, whatever the application's locale.
module Api::V1::JournalWrites
  extend ActiveSupport::Concern

  included do
    around_action :write_in_english
    before_action :set_game
    before_action :require_rules_version!

    rescue_from(ProtocolJournalService::GameFinished) do
      render_error(:conflict, "game_finished", "The game is finished", { result: @game.result })
    end
    # Declared after GameFinished, its parent: the last match wins.
    rescue_from(ProtocolJournalService::FinishOutdated) do
      render_error(:conflict, "finish_outdated", "The game was finished and its result reset after this finish was made")
    end
    rescue_from(ProtocolJournalService::RulesVersionMismatch) do |error|
      render_error(:conflict, "rules_version_mismatch", "The rules version of the client does not match the server",
                   { server: GameProtocolEvent::RULES_VERSION, client: error.client })
    end
    rescue_from(ProtocolJournalService::EventRejected) do |error|
      render_error(:unprocessable_content, "event_invalid", error.message, error.details)
    end
  end

  private

  def write_in_english(&)
    I18n.with_locale(:en, &)
  end

  def require_rules_version!
    render_error(:unprocessable_content, "rules_version_required", "rules_version is required") if params[:rules_version].blank?
  end

  def journal(**)
    ProtocolJournalService.new(@game, sender: writer_sender, rules_version:, **)
  end

  # A query parameter is always text, and a JSON client may send the number as text too.
  def rules_version
    value = params[:rules_version].to_s
    Integer(value, 10, exception: false) || value
  end
end
