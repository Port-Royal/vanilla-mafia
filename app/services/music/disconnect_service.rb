module Music
  # Revokes the source's grant at the service and deletes the source with its playlists. A failed revoke does not
  # keep the source: the judge asked to disconnect, and the grant can still be removed in the Google account.
  class DisconnectService
    def self.call(source) = new(source).call

    def initialize(source)
      @source = source
    end

    def call
      revoke
      @source.destroy!
    end

    private

    def revoke
      @source.connector.revoke
    rescue Connector::Error => e
      Rails.logger.warn({ event: "music.revoke_failed", source_id: @source.id, service: @source.service, code: e.code }.to_json)
    end
  end
end
