module LiveProtocolsHelper
  # The grey note under an in-progress game in the protocols list: who leads its live protocol, if anyone does.
  def writer_note(game)
    writer = game.game_writer
    return unless writer && writer.leads?

    text = writer.kind == "api_token" ? t("game_protocols.index.led_by_mafhost") : t("game_protocols.index.led_by", user: writer.user_name)
    tag.span(text, class: "writer-note block text-xs text-ink-muted")
  end
end
