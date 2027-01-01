# The judges' live updates of a game's live protocol: who leads the journal and that the journal changed, for the web
# page that is not the writer. Only a signed-in user with the live protocol access subscribes: this is the judge
# information GameProtocolChannel, which admits the public, never carries. A journal change is only a signal; the page
# reads the journal itself. It also goes out when the protocol form finishes the game or sets it back in progress:
# `finished` tells the page that writes, which ignores the signals of its own changes, when to stop, and `finishes_count`
# which finish that is: a signal may reach the page after the result was reset.
class LiveProtocolChannel < ApplicationCable::Channel
  # Call both inside Game#with_stored_state, with the game it yields: the messages then go out in the order of the changes.
  def self.journal_changed(stored)
    broadcast_to(stored, { scope: "journal", finished: !stored.in_progress?, finishes_count: stored.finishes_count })
  end

  def self.writer_changed(stored)
    broadcast_to(stored, { scope: "writer", writer: GameWriterSerializer.new(stored.game_writer).for_judges })
  end

  def subscribed
    game = Game.find_by(id: params[:game_id])
    return reject unless game && current_user && current_user.live_protocol_access?

    stream_for game
  end
end
