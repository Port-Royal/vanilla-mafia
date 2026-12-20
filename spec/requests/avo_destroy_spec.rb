# frozen_string_literal: true

require "rails_helper"

# Avo's delete button sends a Turbo DELETE and shows a refused destroy as a flash alert in the turbo stream it answers
# with, so these specs ask for that format, as the browser does.
RSpec.describe "Avo destroy of records with dependents" do
  let_it_be(:admin) { create(:user, :admin) }
  let(:turbo_stream) { { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" } }
  let(:alert) { Nokogiri::HTML(response.body).at_css(".alert__title").text.strip }

  before { sign_in admin }

  describe "DELETE /avo/resources/competitions/:id" do
    let!(:competition) { create(:competition) }

    context "when a news article is linked to the competition" do
      let!(:news) { create(:news, competition:) }

      it "deletes the competition" do
        expect { delete "/avo/resources/competitions/#{competition.slug}", headers: turbo_stream }
          .to change(Competition, :count).by(-1)
      end

      it "keeps the news article, unlinked" do
        delete "/avo/resources/competitions/#{competition.slug}", headers: turbo_stream
        expect(news.reload.competition_id).to be_nil
      end
    end

    context "when an award was given in the competition" do
      before do
        create(:player_award, competition:)
        delete "/avo/resources/competitions/#{competition.slug}", headers: turbo_stream
      end

      it "keeps the competition" do
        expect(Competition.exists?(competition.id)).to be(true)
      end

      it "answers with the flash alert, not an error page" do
        expect(response).to have_http_status(:ok)
      end

      it "tells the admin why, and only that" do
        expect(alert).to eq("Невозможно удалить запись, так как существуют зависимости: награды игроков")
      end
    end

    context "when an award was given in a stage of the competition" do
      let!(:competition) { create(:competition, :season) }
      let!(:stage) { create(:competition, :series, parent: competition) }

      before do
        create(:player_award, competition: stage)
        delete "/avo/resources/competitions/#{competition.slug}", headers: turbo_stream
      end

      it "keeps the competition and its stage" do
        expect(Competition.where(id: [ competition.id, stage.id ]).count).to eq(2)
      end

      it "tells the admin what in the stages blocks the delete" do
        expect(alert).to eq("Невозможно удалить запись, так как во вложенных этапах есть награды игроков")
      end
    end

    context "when nothing depends on the competition" do
      it "deletes the competition" do
        expect { delete "/avo/resources/competitions/#{competition.slug}", headers: turbo_stream }
          .to change(Competition, :count).by(-1)
      end
    end
  end

  describe "DELETE /avo/resources/episodes/:id" do
    let!(:episode) { create(:episode) }

    before do
      create(:playlist_episode, episode:)
      create(:playback_position, episode:)
    end

    it "deletes the episode with its playlist entries and playback positions" do
      expect { delete "/avo/resources/episodes/#{episode.id}", headers: turbo_stream }
        .to change(Episode, :count).by(-1)
        .and change(PlaylistEpisode, :count).by(-1)
        .and change(PlaybackPosition, :count).by(-1)
    end
  end

  describe "DELETE /avo/resources/roles/:id" do
    let!(:role) { create(:role) }

    before do
      create(:game_participation, role:)
      delete "/avo/resources/roles/#{role.code}", headers: turbo_stream
    end

    it "keeps the role" do
      expect(Role.exists?(role.code)).to be(true)
    end

    it "answers with the flash alert, not an error page" do
      expect(response).to have_http_status(:ok)
    end

    it "tells the admin why, and only that" do
      expect(alert).to eq("Невозможно удалить запись, так как существуют зависимости: участия в играх")
    end
  end

  # A destroy that raises, as dependent: :restrict_with_exception does, still reaches Avo's rescue. User's news was the
  # one such association, and #1419 turns it into :nullify, so the raise is stubbed here to keep the path covered.
  describe "DELETE of a record whose destroy raises" do
    let!(:role) { create(:role) }

    before do
      allow_any_instance_of(Role).to receive(:destroy)
        .and_raise(ActiveRecord::DeleteRestrictionError.new(:game_participations))
      delete "/avo/resources/roles/#{role.code}", headers: turbo_stream
    end

    it "keeps the record" do
      expect(Role.exists?(role.code)).to be(true)
    end

    it "answers with the flash alert, not an error page" do
      expect(response).to have_http_status(:ok)
    end

    it "tells the admin the exception's reason" do
      expect(alert).to eq("Cannot delete record because of dependent game_participations")
    end
  end
end
