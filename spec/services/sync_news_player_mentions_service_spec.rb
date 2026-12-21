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

      context "when the row of a player still linked exists" do
        let!(:kept) { news.player_mentions.find_by!(player: ivan) }

        it "keeps that row" do
          described_class.call(news)
          expect(news.player_mentions.sole).to eq(kept)
        end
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

    context "when a concurrent run inserts the mention just before this run does" do
      let(:html) { "<div>#{link(alex)}</div>" }
      let(:concurrent_insert) do
        inserted = false
        lambda do |_name, _id, payload|
          next if inserted || !payload[:sql].match?(/\AINSERT INTO "news_player_mentions"/i)

          inserted = true
          NewsPlayerMention.connection.execute(<<~SQL.squish)
            INSERT INTO news_player_mentions (news_id, player_id, created_at, updated_at)
            VALUES (#{news.id}, #{alex.id}, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
          SQL
        end
      end

      # Runs the insert when our INSERT starts, before the database sees it.
      let(:start_hook) do
        Struct.new(:callback) do
          def start(name, id, payload) = callback.call(name, id, payload)
          def finish(*) = nil
        end.new(concurrent_insert)
      end

      before { news }

      around do |example|
        subscriber = ActiveSupport::Notifications.subscribe("sql.active_record", start_hook)
        example.run
      ensure
        ActiveSupport::Notifications.unsubscribe(subscriber)
      end

      it "keeps the one mention without raising" do
        expect { described_class.call(news) }.not_to raise_error
        expect(mentioned).to contain_exactly(alex)
      end
    end

    context "when several players are newly linked" do
      include SqlQueries

      let_it_be(:boris) { create(:player, name: "Boris") }

      let(:html) { "<div>#{link(alex)} #{link(ivan)} #{link(boris)}</div>" }
      let(:single_link) { create(:news, content: "<div>#{link(alex)}</div>") }
      let(:queries_for) { ->(item) { queries_during { described_class.call(item) }.size } }

      it "runs as many queries as for a single player" do
        expect(queries_for.call(news)).to eq(queries_for.call(single_link))
      end
    end
  end
end
