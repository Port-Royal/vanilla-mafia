require "rails_helper"

RSpec.describe SyncNewsPlayerMentionsService do
  let_it_be(:alex) { create(:player, name: "Alex") }
  let_it_be(:ivan) { create(:player, name: "Иван") }

  let(:news) { create(:news, content: html) }
  let(:mentioned) { news.reload.mentioned_players }

  def link(player, href = "/players/#{player.slug}")
    %(<a href="#{href}">#{player.name}</a>)
  end

  describe ".call" do
    context "when the content links players" do
      let(:html) { "<div>#{link(alex)} passed to #{link(ivan)}</div>" }

      it "records a mention for each linked player" do
        described_class.call(news)
        expect(mentioned).to contain_exactly(alex, ivan)
      end
    end

    context "when a player is linked twice" do
      let(:html) { "<div>#{link(alex)} and #{link(alex)}</div>" }

      it "records one mention" do
        described_class.call(news)
        expect(news.player_mentions.count).to eq(1)
      end
    end

    context "when a player link carries the site host, a trailing slash or a query" do
      let(:html) do
        "<div>#{link(alex, "https://cnxmafia.org/players/#{alex.slug}/")} #{link(ivan, "/players/#{ivan.slug}?tab=games")}</div>"
      end

      it "records the linked players" do
        described_class.call(news)
        expect(mentioned).to contain_exactly(alex, ivan)
      end
    end

    context "when a link points elsewhere" do
      let(:html) do
        %(<div><a href="/news/#{alex.slug}">Alex</a> <a href="/players">all</a> <a href="/players/#{alex.slug}/games">games</a> <a>bare</a> Иван</div>)
      end

      it "records no mention" do
        described_class.call(news)
        expect(mentioned).to be_empty
      end
    end

    context "when a link names a slug no player has" do
      let(:html) { %(<div><a href="/players/nobody">Nobody</a></div>) }

      it "records no mention" do
        described_class.call(news)
        expect(mentioned).to be_empty
      end
    end

    context "when the content no longer links a mentioned player" do
      let(:html) { "<div>#{link(ivan)} won</div>" }

      before do
        news.player_mentions.create!(player: alex)
        news.player_mentions.create!(player: ivan)
      end

      it "removes the stale mention" do
        described_class.call(news)
        expect(mentioned).to contain_exactly(ivan)
      end

      it "keeps the row of a player still linked" do
        kept = news.player_mentions.find_by!(player: ivan)
        described_class.call(news)
        expect(news.player_mentions.sole).to eq(kept)
      end
    end

    context "when the content is blank" do
      let(:html) { "" }

      before { news.player_mentions.create!(player: alex) }

      it "removes every mention" do
        described_class.call(news)
        expect(mentioned).to be_empty
      end
    end

    context "when the news item has no body at all" do
      let(:news) { create(:news) }

      before { news.player_mentions.create!(player: alex) }

      it "removes every mention" do
        described_class.call(news)
        expect(mentioned).to be_empty
      end
    end

    context "when another news item mentions the same player" do
      let(:html) { "<div>no links</div>" }
      let!(:other) { create(:news).tap { |n| n.player_mentions.create!(player: alex) } }

      it "leaves the other news item's mention alone" do
        described_class.call(news)
        expect(other.reload.mentioned_players).to contain_exactly(alex)
      end
    end

    context "when a concurrent run inserted the mention first" do
      let(:html) { "<div>#{link(alex)}</div>" }

      before do
        allow(NewsPlayerMention).to receive(:find_or_create_by!)
          .and_raise(ActiveRecord::RecordInvalid.new(NewsPlayerMention.new))
      end

      it "does not raise" do
        expect { described_class.call(news) }.not_to raise_error
      end
    end

    context "when recording a mention fails for another reason" do
      let(:html) { "<div>#{link(alex)}</div>" }

      before { allow(NewsPlayerMention).to receive(:find_or_create_by!).and_raise(ActiveRecord::RecordNotSaved) }

      it "lets the error through" do
        expect { described_class.call(news) }.to raise_error(ActiveRecord::RecordNotSaved)
      end
    end
  end
end
