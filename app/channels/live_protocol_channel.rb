# The judges' live updates of a game's live protocol: who leads the journal and that the journal changed, for the web
# page that is not the writer. Only a signed-in user with the live protocol access subscribes: this is the judge
# information GameProtocolChannel, which admits the public, never carries. A journal change is only a signal; the page
# reads the journal itself. It also goes out when the protocol form finishes the game or sets it back in progress:
# `finished` tells the page that writes, which ignores the signals of its own changes, when to stop.
class LiveProtocolChannel < ApplicationCable::Channel
  def self.journal_changed(game)
    broadcast_to(game, { scope: "journal", finished: !game.in_progress? })
  end

  def self.writer_changed(game, writer)
    broadcast_to(game, { scope: "writer", writer: GameWriterSerializer.new(writer).for_judges })
  end

  def subscribed
    game = Game.find_by(id: params[:game_id])
    return reject unless game && current_user && current_user.live_protocol_access?

    stream_for game
  end
end
