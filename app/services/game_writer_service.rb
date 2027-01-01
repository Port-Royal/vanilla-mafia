# One writer per game: who may write a game's journal (contract: "One writer per game" in
# docs/superpowers/specs/2026-12-02-mafhost-api-design.md). A write claims a game nobody leads for its sender, but only
# when the sender was the game's last writer or the game never had one: a client that lost the claim cannot win it
# back by a write and claims explicitly. Every change of the writer goes to the judges over LiveProtocolChannel once it
# commits, never to the public GameProtocolChannel. Another request may change the writer between the commit and the
# message, so the message names the writer stored when it goes out: the last one is never out of date.
class GameWriterService
  class Conflict < StandardError
    attr_reader :writer

    def initialize(writer)
      @writer = writer
      super("Another writer leads this game")
    end
  end

  def initialize(game, sender)
    @game = game
    @sender = sender
  end

  # For a write that changes the game (events, a delete, the host state). The caller holds the game's row lock and
  # checks this only when the request would change something, so a retry is never refused. A caller with messages of its
  # own gives a block: it is called when the writer changes, and the caller then tells the judges along with them.
  def claim_for_write!(&on_change)
    writer = @game.game_writer
    raise Conflict, writer unless writer.nil? || writer.held_by?(@sender)

    take(writer, &on_change) unless writer && writer.leads?
  end

  # An explicit claim: a free game, or any game with a take over. Returns the writer. A finished game is refused
  # (ProtocolJournalService::GameFinished) before the writer is, unless the sender already leads it: nothing new.
  # `last_claimed_at` is the last claim the sender knows of, as GameWriterSerializer gives it: with a later one on record
  # the sender has missed a writer, whose journal it does not show, so only a take over gets the game.
  def claim!(take_over:, last_claimed_at: nil)
    @game.with_lock do
      writer = @game.game_writer
      next if writer && writer.leads? && writer.held_by?(@sender)
      raise ProtocolJournalService::GameFinished unless @game.in_progress?
      raise Conflict, writer if writer && !take_over && (writer.leads? || missed?(writer, last_claimed_at))

      take(writer)
    end
    @game.game_writer
  end

  # Ends the sender's claim; anyone else's stays.
  def release!
    @game.with_lock do
      writer = @game.game_writer
      next unless writer && writer.leads? && writer.held_by?(@sender)

      writer.update!(released_at: Time.current)
      announce
    end
  end

  private

  def missed?(writer, last_claimed_at)
    last_claimed_at.present? && last_claimed_at != GameWriterSerializer.new(writer).for_judges[:claimed_at]
  end

  def take(writer)
    writer ||= @game.build_game_writer
    writer.take(@sender, Time.current)
    block_given? ? yield : announce
  end

  def announce
    ActiveRecord.after_all_transactions_commit { @game.with_stored_state { |stored| LiveProtocolChannel.writer_changed(stored) } }
  end
end
