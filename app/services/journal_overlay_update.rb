# Collects what one journal write changed for the overlay and sends it once the write commits, in the order it was noted.
# Another request may save the game between the commit and the messages, so only what changed is noted, and the values are
# read from the game as it is stored when they go out. They all go out under one lock: a judge who hides the roles does
# it either before the lock, and no role goes out, or after the last message, and the overlay then forgets the roles.
# The judges' pages hear who leads and that the journal changed under the same lock: a judge who takes the game over or
# sets it back in progress does it before the lock, and the message says so, or after it, and the message of that change
# is the last one.
class JournalOverlayUpdate
  # Viewers see who stands for the vote, the shots and, with roles public, the checks; the overlay also follows the
  # phase to switch OBS scenes.
  LISTS = {
    "nominees" => ->(game) { { seats: game.current_nominees } },
    "shots" => ->(game) { { shots: game.public_shots } },
    "checks" => ->(game) { { checks: game.public_checks } },
    "fouls" => ->(game) { { fouls: game.public_fouls } },
    "phase" => ->(game) { { phase: game.overlay_phase } }
  }.freeze

  def self.lists(game)
    LISTS.transform_values { |payload| payload.call(game) }
  end

  def initialize(game)
    @game = game
    @messages = []
  end

  def writer_changed
    note { |stored| LiveProtocolChannel.writer_changed(stored) }
  end

  def journal_changed
    note { |stored| LiveProtocolChannel.journal_changed(stored) }
  end

  def participation_changed(seat, field)
    note { |stored| broadcast_participation(stored, seat, field) }
  end

  def roles_revealed
    note { |stored| BroadcastOverlayRolesService.call(game: stored) if stored.roles_public? }
  end

  def list_changed(scope)
    note { |stored| GameProtocolChannel.broadcast_to(stored, { scope: }.merge(LISTS.fetch(scope).call(stored))) }
  end

  def send_after_commit
    return if @messages.empty?

    ActiveRecord.after_all_transactions_commit do
      @game.with_stored_state { |stored| @messages.each { |message| message.call(stored) } }
    end
  end

  private

  def note(&message)
    @messages << message
  end

  # GameProtocolChannel admits anyone while the game runs, so a role goes out only while roles are public. A seat
  # emptied since the write has nothing to send.
  def broadcast_participation(stored, seat, field)
    return if field == "role_code" && !stored.roles_public?

    participation = stored.game_participations.find_by(seat:)
    return unless participation

    GameProtocolChannel.broadcast_to(stored, { scope: "participation", seat:, field:, value: participation.public_send(field) })
  end
end
