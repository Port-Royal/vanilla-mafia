require "rails_helper"

RSpec.describe HelpController do
  describe "PAGES" do
    it { expect(described_class::PAGES).to be_frozen }
  end

  describe "TOGGLED_PAGES" do
    it { expect(described_class::TOGGLED_PAGES).to be_frozen }
  end

  describe "GET /help" do
    it "renders the help index" do
      get help_index_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(I18n.t("help.index.title"))
    end

    it "always lists the pages that are not tied to a feature" do
      get help_index_path

      expect(response.body).to include(I18n.t("help.pages.obs-overlay.title"))
        .and include(I18n.t("help.pages.podcast-feed.title"))
    end

    context "when the game breakdown toggle is on" do
      let!(:toggle) { create(:feature_toggle, key: "game_breakdown", enabled: true) }

      it "lists the breakdown page" do
        get help_index_path
        expect(response.body).to include(I18n.t("help.pages.game-breakdown.title"))
      end
    end

    context "when the game breakdown toggle is off" do
      let!(:toggle) { create(:feature_toggle, key: "game_breakdown", enabled: false) }

      it "hides the breakdown page" do
        get help_index_path
        expect(response.body).not_to include(I18n.t("help.pages.game-breakdown.title"))
      end
    end

    context "when the game breakdown toggle was never set" do
      it "hides the breakdown page" do
        get help_index_path
        expect(response.body).not_to include(I18n.t("help.pages.game-breakdown.title"))
      end
    end
  end

  describe "GET /help/game-breakdown" do
    context "when the toggle is on" do
      let!(:toggle) { create(:feature_toggle, key: "game_breakdown", enabled: true) }

      it "renders the page" do
        get help_path(slug: "game-breakdown")
        expect(response).to have_http_status(:ok)
      end

      it "renders every section" do
        get help_path(slug: "game-breakdown")

        expect(response.body).to include(I18n.t("help.pages.game-breakdown.difference_title"))
          .and include(I18n.t("help.pages.game-breakdown.create_title"))
          .and include(I18n.t("help.pages.game-breakdown.roles_mode_title"))
          .and include(I18n.t("help.pages.game-breakdown.phases_title"))
          .and include(I18n.t("help.pages.game-breakdown.automatic_title"))
          .and include(I18n.t("help.pages.game-breakdown.warnings_title"))
          .and include(I18n.t("help.pages.game-breakdown.result_title"))
          .and include(I18n.t("help.pages.game-breakdown.view_title"))
      end
    end

    # The page would describe something the reader cannot reach.
    context "when the toggle is off" do
      let!(:toggle) { create(:feature_toggle, key: "game_breakdown", enabled: false) }

      it "returns not found" do
        get help_path(slug: "game-breakdown")
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when the toggle was never set" do
      it "returns not found" do
        get help_path(slug: "game-breakdown")
        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "GET /help/:slug" do
    context "when help page exists" do
      it "renders the page" do
        get help_path(slug: "obs-overlay")

        expect(response).to have_http_status(:ok)
      end

      it "renders OBS overlay help content" do
        get help_path(slug: "obs-overlay")

        expect(response.body).to include(I18n.t("help.pages.obs-overlay.setup_title"))
        expect(response.body).to include(I18n.t("help.pages.obs-overlay.recommended_title"))
        expect(response.body).to include(I18n.t("help.pages.obs-overlay.display_title"))
        expect(response.body).to include(I18n.t("help.pages.obs-overlay.judge_title"))
        expect(response.body).to include(I18n.t("help.pages.obs-overlay.realtime_title"))
      end

      context "with the redesigned overlay" do
        let(:page_text) { response.parsed_body.at_css("main").text }

        before { get help_path(slug: "obs-overlay") }

        it "tells to size the source to the canvas and not to stretch it" do
          expect(page_text).to include(I18n.t("help.pages.obs-overlay.step_set_size"), I18n.t("help.pages.obs-overlay.step_position"))
        end

        it "recommends the table overlay URL" do
          expect(page_text).to include("https://vanilla-mafia.ru/overlay", "/overlay/tables/2")
        end

        it "explains the page permissions and naming the scenes in the URL" do
          expect(page_text).to include(I18n.t("help.pages.obs-overlay.scenes_step_permissions"), I18n.t("help.pages.obs-overlay.scenes_step_url"))
        end

        it "has no built-in scene names to turn on" do
          expect(page_text).not_to include("obs_scenes")
        end

        it "tells to keep the source running in every switched scene" do
          expect(page_text).to include(I18n.t("help.pages.obs-overlay.scenes_source"))
        end

        it "explains how the table overlay follows the games" do
          expect(page_text).to include(I18n.t("help.pages.obs-overlay.table_follow"))
        end

        it "still shows the overlay URL for a single game" do
          expect(page_text).to include("https://vanilla-mafia.ru/games/season-6-series-1-game-3/overlay")
        end

        it "describes every protocol display setting by its form label" do
          expect(page_text).to include(*%i[hide_roles hide_game_info hide_table_info].map { |setting| Game.human_attribute_name(setting) })
        end

        it "no longer mentions the old display URL parameters" do
          expect(page_text).not_to match(/font_size|color=|hide_seats|hide_status|hide_roles=|overlay\?(?!scene_)/)
        end
      end
    end

    context "when podcast feed help page is requested" do
      it "renders the page" do
        get help_path(slug: "podcast-feed")

        expect(response).to have_http_status(:ok)
      end

      it "renders podcast feed help content" do
        get help_path(slug: "podcast-feed")

        expect(response.body).to include(I18n.t("help.pages.podcast-feed.title"))
        expect(response.body).to include(I18n.t("help.pages.podcast-feed.intro"))
        expect(response.body).to include(I18n.t("help.pages.podcast-feed.apple_title"))
        expect(response.body).to include(I18n.t("help.pages.podcast-feed.pocket_casts_title"))
        expect(response.body).to include(I18n.t("help.pages.podcast-feed.castbox_title"))
        expect(response.body).to include(I18n.t("help.pages.podcast-feed.generic_title"))
        expect(response.body).to include(I18n.t("help.pages.podcast-feed.privacy_title"))
      end
    end

    context "when help page does not exist" do
      it "returns not found" do
        get help_path(slug: "nonexistent-page")

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "GET /help/live-protocol" do
    context "when the toggle is on" do
      let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }

      it "is listed on the index" do
        get help_index_path

        expect(response.body).to include(I18n.t("help.pages.live-protocol.title"))
      end

      it "renders every section" do
        get help_path(slug: "live-protocol")

        expect(response.body).to include(I18n.t("help.pages.live-protocol.start_title"))
          .and include(I18n.t("help.pages.live-protocol.keys_title"))
          .and include(I18n.t("help.pages.live-protocol.undo_title"))
          .and include(I18n.t("help.pages.live-protocol.roles_title"))
          .and include(I18n.t("help.pages.live-protocol.network_title"))
          .and include(I18n.t("help.pages.live-protocol.after_title"))
      end

      it "lists the keys of every stage" do
        get help_path(slug: "live-protocol")

        expect(response.body).to include(I18n.t("help.pages.live-protocol.stages.speech")).and include(I18n.t("help.pages.live-protocol.stages.night"))
      end
    end

    context "when the toggle is off" do
      let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: false) }

      it "returns not found" do
        get help_path(slug: "live-protocol")

        expect(response).to have_http_status(:not_found)
      end

      it "is not listed on the index" do
        get help_index_path

        expect(response.body).not_to include(I18n.t("help.pages.live-protocol.title"))
      end
    end

    context "when the toggle was never set" do
      it "returns not found" do
        get help_path(slug: "live-protocol")

        expect(response).to have_http_status(:not_found)
      end

      it "is not listed on the index" do
        get help_index_path

        expect(response.body).not_to include(I18n.t("help.pages.live-protocol.title"))
      end
    end
  end

  describe "GET /help/mafhost" do
    context "when the live protocol toggle is on" do
      let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }

      it "renders the page" do
        get help_path(slug: "mafhost")

        expect(response).to have_http_status(:ok)
      end

      it "is listed on the index" do
        get help_index_path

        expect(response.body).to include(I18n.t("help.pages.mafhost.title"))
      end
    end

    context "when the live protocol toggle is off" do
      let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: false) }

      it "returns not found" do
        get help_path(slug: "mafhost")

        expect(response).to have_http_status(:not_found)
      end

      it "is not listed on the index" do
        get help_index_path

        expect(response.body).not_to include(I18n.t("help.pages.mafhost.title"))
      end
    end

    context "when the live protocol toggle was never set" do
      it "returns not found" do
        get help_path(slug: "mafhost")

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "GET /help/music-sync" do
    context "when the music sync toggle is on" do
      let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: true) }

      it "renders the page" do
        get help_path(slug: "music-sync")

        expect(response).to have_http_status(:ok)
      end

      it "is listed on the index" do
        get help_index_path

        expect(response.body).to include(I18n.t("help.pages.music-sync.title"))
      end
    end

    context "when the music sync toggle is off" do
      let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: false) }

      it "returns not found" do
        get help_path(slug: "music-sync")

        expect(response).to have_http_status(:not_found)
      end

      it "is not listed on the index" do
        get help_index_path

        expect(response.body).not_to include(I18n.t("help.pages.music-sync.title"))
      end
    end

    context "when the music sync toggle was never set" do
      it "returns not found" do
        get help_path(slug: "music-sync")

        expect(response).to have_http_status(:not_found)
      end
    end

    context "when only the live protocol is on" do
      let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }

      it "returns not found" do
        get help_path(slug: "music-sync")

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "GET /help/obs-overlay" do
    it "describes the overlay blocks" do
      get help_path(slug: "obs-overlay")

      expect(response.body).to include(I18n.t("help.pages.obs-overlay.blocks_title"))
        .and include(I18n.t("help.pages.obs-overlay.block_night"))
    end

    describe "the broadcast scenes section" do
      let(:section) { response.parsed_body.at_css("h2#broadcast") }
      let(:rows) { response.parsed_body.css("#broadcast-keys tbody tr").map { |row| row.css("td").map { |cell| cell.text.strip } } }
      let(:scope) { "help.pages.obs-overlay" }

      before { get help_path(slug: "obs-overlay") }

      it { expect(section.text).to eq(I18n.t("#{scope}.broadcast_title")) }

      it "documents every key a page can mark an element with" do
        expect(rows).to eq(
          BroadcastTable::CLUB_KEYS.map { |key| [ %(data-club="#{key}"), I18n.t("#{scope}.broadcast_club_#{key}") ] } +
          BroadcastTable::INFO_KEYS.map { |key| [ %(data-info="#{key}"), I18n.t("#{scope}.broadcast_info_#{key}") ] }
        )
      end

      it "shows the addresses of table 1 and of another table" do
        expect(response.parsed_body.at_css("main").text)
          .to include(I18n.t("#{scope}.broadcast_url_example"), I18n.t("#{scope}.broadcast_tables"), I18n.t("#{scope}.broadcast_table_url_example"))
      end

      it "explains the generated files, the cover data and the sandbox" do
        expect(response.parsed_body.at_css("main").text)
          .to include(I18n.t("#{scope}.broadcast_data"), I18n.t("#{scope}.broadcast_cover"), I18n.t("#{scope}.broadcast_sandbox"),
                      I18n.t("#{scope}.broadcast_fallback"))
      end

      it "names the styles the site comes with" do
        expect(response.parsed_body.at_css("main").text)
          .to include(I18n.t("#{scope}.broadcast_step_style"), *DefaultBroadcastStyles::STYLES.map { |style| "«#{style.fetch(:name)}»" })
      end

      it "shows how to mark the announcement panel" do
        expect(response.parsed_body.css("pre").map(&:text)).to include(I18n.t("#{scope}.broadcast_panel_example"))
      end
    end
  end
end

RSpec.describe "Help pages" do
  let(:document) { Nokogiri::HTML(response.body) }
  let(:main) { document.at_css("main") }
  let(:rows) { document.css("#help-pages li") }
  let(:contents_links) { document.css("nav#help-contents a") }
  let(:section_headings) { document.css("#help-body h2") }

  def toggle(key)
    FeatureToggle.create!(key:, enabled: true)
  end

  describe "GET /help" do
    context "with no toggled feature on" do
      before { get help_index_path }

      it "titles the page" do
        expect(main.at_css("h1").text.strip).to eq(I18n.t("help.index.title"))
      end

      it "lists the pages that are not tied to a feature, in order" do
        expect(rows.map { |row| row.at_css("[data-part='title']").text.strip })
          .to eq([ I18n.t("help.pages.obs-overlay.title"), I18n.t("help.pages.podcast-feed.title") ])
      end

      it "links each row to its page" do
        expect(rows.map { |row| row.at_css("a")["href"] })
          .to eq([ help_path(slug: "obs-overlay"), help_path(slug: "podcast-feed") ])
      end

      it "shows the summary under the title" do
        expect(rows.first.at_css("[data-part='summary']").text.strip).to eq(I18n.t("help.pages.obs-overlay.summary"))
      end
    end

    context "with every toggled feature on" do
      before do
        toggle("game_breakdown")
        toggle("live_protocol")
        toggle("music_sync")
        get help_index_path
      end

      it "lists every page in the controller's order" do
        expect(rows.map { |row| row.at_css("a")["href"] })
          .to eq(HelpController::PAGES.map { |slug| help_path(slug:) })
      end

      it "lists the MafHost page right after the live protocol, and the music sync page last" do
        expect(rows.map { |row| row.at_css("a")["href"] })
          .to eq(%w[obs-overlay podcast-feed game-breakdown live-protocol mafhost music-sync].map { |slug| help_path(slug:) })
      end

      it "summarises the MafHost page" do
        expect(rows[-2].at_css("[data-part='summary']").text.strip).to eq(I18n.t("help.pages.mafhost.summary"))
      end

      it "summarises the music sync page" do
        expect(rows.last.at_css("[data-part='summary']").text.strip)
          .to eq("Как подключить YouTube, выбрать плейлист и что MafHost делает с его треками")
      end
    end

    context "with only the music sync on" do
      before do
        toggle("music_sync")
        get help_index_path
      end

      it "lists the music sync page without the MafHost page" do
        expect(rows.map { |row| row.at_css("a")["href"] })
          .to eq(%w[obs-overlay podcast-feed music-sync].map { |slug| help_path(slug:) })
      end
    end
  end

  describe "GET /help/:slug" do
    context "with the OBS overlay page" do
      before { get help_path(slug: "obs-overlay") }

      it "titles the page" do
        expect(main.at_css("h1").text.strip).to eq(I18n.t("help.pages.obs-overlay.title"))
      end

      it "links back to the help index in the breadcrumb" do
        expect(main.at_css("nav[aria-label='Breadcrumb'] a")["href"]).to eq(help_index_path)
      end

      it "marks the current page in the breadcrumb" do
        expect(main.at_css("nav[aria-label='Breadcrumb'] [aria-current='page']").text.strip)
          .to eq(I18n.t("help.pages.obs-overlay.title"))
      end

      it "renders every section heading" do
        expect(section_headings.map { |heading| heading.text.strip })
          .to eq(%w[setup recommended display judge blocks realtime broadcast scenes].map { |key| I18n.t("help.pages.obs-overlay.#{key}_title") })
      end

      it "labels the contents" do
        expect(document.at_css("nav#help-contents")["aria-label"]).to eq(I18n.t("help.redesign.contents"))
      end

      it "lists the sections in the contents, in order" do
        expect(contents_links.map { |link| link.text.strip }).to eq(section_headings.map { |heading| heading.text.strip })
      end

      it "links the contents to the section anchors" do
        expect(contents_links.map { |link| link["href"] }).to eq(section_headings.map { |heading| "##{heading['id']}" })
      end

      it "anchors the sections by their key" do
        expect(section_headings.first["id"]).to eq("setup")
      end

      it "shows the URL examples as code blocks" do
        expect(document.css("#help-body pre").map { |pre| pre.text.strip })
          .to eq(%w[url_example game_url_example broadcast_url_example broadcast_table_url_example broadcast_panel_example scenes_url_example].map { |key| I18n.t("help.pages.obs-overlay.#{key}") })
      end

      it "renders the settings tables in the new style" do
        expect(document.css("#help-body table.vm-table").size).to eq(4)
      end

      it "lists a scene parameter for every phase, without default names" do
        expect(document.css("#help-body table.vm-table").last.css("tr").map { |row| row.css("th, td").map { |cell| cell.text.strip } })
          .to eq([ %w[scenes_column_phase scenes_column_param].map { |key| I18n.t("help.pages.obs-overlay.#{key}") } ] +
                 GameProtocolEvent::Phase::ALL.map { |phase| [ I18n.t("help.pages.obs-overlay.scenes_phase_#{phase}"), "scene_#{phase}" ] })
      end

      it "describes every protocol display setting by its form label" do
        expect(main.text).to include(*%i[hide_roles hide_game_info hide_table_info hide_host_state].map { |setting| Game.human_attribute_name(setting) })
      end

      it "describes the phase and timer setting in the display table" do
        expect(document.css("#help-body table.vm-table")[1].css("tr").map { |row| row.css("td").map { |cell| cell.text.strip } })
          .to include([ "Скрыть фазу и таймер", "Убирает блок фазы и таймера сверху по центру и подсветку места говорящего." ])
      end

      it "lists the overlay blocks" do
        expect(main.text).to include(I18n.t("help.pages.obs-overlay.block_night"))
      end
    end

    # MafHost drives the phase, the timer and the pause, and it only reaches the site while the live protocol is on.
    context "with the OBS overlay page and the live protocol on" do
      let(:scene_rows) { document.css("#help-body table.vm-table").last.css("tbody tr").map { |row| row.css("td").map { |cell| cell.text.strip } } }
      let(:timer_section) { document.at_css("#help-body h2#timer") }

      before do
        toggle("live_protocol")
        get help_path(slug: "obs-overlay")
      end

      it "puts the phase and timer section right after the display settings" do
        expect(section_headings.map { |heading| heading.text.strip })
          .to eq(%w[setup recommended display timer judge blocks realtime broadcast scenes].map { |key| I18n.t("help.pages.obs-overlay.#{key}_title") })
      end

      it "titles the phase and timer section" do
        expect(timer_section.text.strip).to eq("Фаза и таймер")
      end

      it "describes the block MafHost shows" do
        expect(main.text.squish).to include("Когда игру ведёт MafHost, сверху по центру оверлея появляется блок: фаза (раздача, день, ночь, техническая пауза), " \
                                             "таймер речи с полосой оставшегося времени, а плитка говорящего игрока подсвечивается.")
      end

      it "explains that the timer runs on the overlay and when the block goes away" do
        expect(main.text).to include("Таймер идёт на самом оверлее, поэтому OBS не нужна связь с телефоном судьи. " \
                                     "Если от MafHost 90 секунд нет вестей, блок пропадает и вернётся, как только связь появится. При игре из браузера блока нет.")
      end

      it "links MafHost to its help page" do
        expect(timer_section.next_element.css("a").map { |link| [ link.text, link["href"] ] }).to eq([ [ "MafHost", help_path(slug: "mafhost") ] ])
      end

      it "adds the pause scene after the protocol phases" do
        expect(scene_rows).to eq(GameProtocolEvent::Phase::ALL.map { |phase| [ I18n.t("help.pages.obs-overlay.scenes_phase_#{phase}"), "scene_#{phase}" ] } +
                                 [ [ "Техническая пауза (из MafHost)", "scene_pause" ] ])
      end

      it "explains how the pause overrides the scene" do
        expect(main.text).to include("Техническую паузу объявляет судья в MafHost. На время паузы оверлей переключает на сцену scene_pause, " \
                                     "после паузы — на сцену текущей фазы игры. Без параметра scene_pause пауза сцену не меняет.")
      end

      it "shows the pause parameter as code" do
        expect(document.css("#help-body p code").map(&:text)).to eq(%w[scene_pause scene_pause])
      end
    end

    context "with the OBS overlay page and the live protocol off" do
      before do
        FeatureToggle.create!(key: "live_protocol", enabled: false)
        get help_path(slug: "obs-overlay")
      end

      it "leaves out the phase and timer section" do
        expect(section_headings.map { |heading| heading["id"] }).to eq(%w[setup recommended display judge blocks realtime broadcast scenes])
      end

      it "does not link to the hidden MafHost page" do
        expect(document.css("#help-body a").map { |link| link["href"] }).not_to include(help_path(slug: "mafhost"))
      end

      it "lists no pause scene" do
        expect(main.text).not_to include("scene_pause")
      end

      it "still describes the phase and timer setting of the protocol form" do
        expect(main.text).to include(Game.human_attribute_name(:hide_host_state))
      end
    end

    context "with the podcast feed page" do
      before { get help_path(slug: "podcast-feed") }

      it "renders the intro" do
        expect(document.at_css("#help-body [data-part='intro']").text.strip).to eq(I18n.t("help.pages.podcast-feed.intro"))
      end

      it "renders every section heading" do
        expect(section_headings.map { |heading| heading.text.strip })
          .to eq(%w[apple pocket_casts castbox generic privacy].map { |key| I18n.t("help.pages.podcast-feed.#{key}_title") })
      end

      it "numbers the steps of each app" do
        expect(document.css("#help-body ol").map { |list| list.css("li").size }).to eq([ 4, 4, 4, 3 ])
      end
    end

    context "with the game breakdown page" do
      before do
        toggle("game_breakdown")
        get help_path(slug: "game-breakdown")
      end

      it "renders every section heading" do
        expect(section_headings.map { |heading| heading.text.strip })
          .to eq(%w[difference create roles_mode phases automatic warnings result view]
                   .map { |key| I18n.t("help.pages.game-breakdown.#{key}_title") })
      end

      it "renders the closing paragraph" do
        expect(main.text).to include(I18n.t("help.pages.game-breakdown.view_description"))
      end
    end

    context "with the game breakdown toggle off" do
      before { get help_path(slug: "game-breakdown") }

      it "returns not found" do
        expect(response).to have_http_status(:not_found)
      end
    end

    context "with the live protocol page" do
      let(:key_tables) { document.css("#help-body table.vm-table") }

      before do
        toggle("live_protocol")
        get help_path(slug: "live-protocol")
      end

      it "renders every section heading" do
        expect(section_headings.map { |heading| heading.text.strip })
          .to eq(%w[start keys undo roles network after].map { |key| I18n.t("help.pages.live-protocol.#{key}_title") })
      end

      it "renders one key table per stage" do
        expect(document.css("#help-body h3").map { |heading| heading.text.strip })
          .to eq(%w[all deal roles speech vote night leaving].map { |stage| I18n.t("help.pages.live-protocol.stages.#{stage}") })
      end

      it "gives each key of a stage its own key cap" do
        expect(key_tables.first.css("kbd").map(&:text))
          .to eq([ "F", "G", "X", "Shift+F", "Shift+G", "Ctrl+Z", "H", "Q", "Shift+D" ])
      end

      it "keeps each key cell's text" do
        expect(key_tables.first.css("tbody tr td:first-child").map(&:text))
          .to eq(I18n.t("help.pages.live-protocol.rows.all").map(&:first))
      end

      it "keeps a cell in words as one key cap" do
        expect(key_tables[2].css("kbd").map(&:text)).to include(I18n.t("help.pages.live-protocol.rows.roles").first.first)
      end

      it "names the columns" do
        expect(key_tables.first.css("th").map { |th| th.text.strip })
          .to eq([ I18n.t("help.pages.live-protocol.key"), I18n.t("help.pages.live-protocol.action") ])
      end

      it "lists the start steps" do
        expect(document.css("#help-body ol li").map { |item| item.text.strip }).to eq(I18n.t("help.pages.live-protocol.start"))
      end

      it "renders the closing paragraph" do
        expect(main.text).to include(I18n.t("help.pages.live-protocol.after"))
      end
    end

    context "with the MafHost page" do
      let(:scope) { "help.pages.mafhost" }

      before do
        toggle("live_protocol")
        get help_path(slug: "mafhost")
      end

      it "titles the page" do
        expect(main.at_css("h1").text.strip).to eq("Игра из MafHost")
      end

      it "renders the intro" do
        expect(document.at_css("#help-body [data-part='intro']").text.strip).to start_with("MafHost — приложение судьи для Android.")
      end

      it "renders the seven numbered sections in order" do
        expect(section_headings.map { |heading| heading.text.strip })
          .to eq([ "1. Создайте токен", "2. Подключите MafHost", "3. Выберите игру", "4. Кто ведёт игру",
                   "5. Без интернета", "6. Завершение игры", "7. Обновление MafHost" ])
      end

      it "anchors the sections by their key" do
        expect(section_headings.map { |heading| heading["id"] }).to eq(%w[token connect game writer offline finish update])
      end

      it "lists the sections in the contents" do
        expect(contents_links.map { |link| link["href"] }).to eq(%w[#token #connect #game #writer #offline #finish #update])
      end

      it "links the token step to the profile" do
        expect(document.at_css("#help-body ol li a")).to have_attributes(text: "Профиль").and(satisfy { |link| link["href"] == edit_profile_path(anchor: "api-tokens") })
      end

      it "links the game step to the judge protocols" do
        expect(document.css("#help-body p a").map { |link| [ link.text, link["href"] ] }).to eq([ [ "протоколах судьи", judge_protocols_path ] ])
      end

      it "shows the site address as code" do
        expect(document.css("#help-body code").map(&:text)).to eq([ "https://example.com" ])
      end

      it "says the token gives access to game protocols" do
        expect(document.at_css("#help-body p.help-note").text.strip)
          .to eq("Один токен — одно устройство. Токен даёт доступ к протоколам игр от вашего имени; храните его как пароль.")
      end

      it "numbers the token and connection steps" do
        expect(document.css("#help-body ol").map { |list| list.css("li").size }).to eq([ 3, 2 ])
      end

      it "describes who runs the game in a table" do
        expect(document.css("#help-body table.vm-table td.font-medium").map { |cell| cell.text.strip })
          .to eq([ "Игру ведёт MafHost", "«Взять ведение»", "Телефон сел или потерян" ])
      end

      it "renders the closing paragraph" do
        expect(main.text).to include(I18n.t("update", scope:))
      end
    end

    context "with the music sync page" do
      let(:table_rows) do
        document.css("#help-body table.vm-table").map { |table| table.css("td.font-medium").map { |cell| cell.text.strip } }
      end
      let(:notification_rows) { document.css("#notifications-rows tbody tr").map { |row| row.css("td").map { |cell| cell.text.strip } } }

      before do
        toggle("music_sync")
        get help_path(slug: "music-sync")
      end

      it "titles the page" do
        expect(main.at_css("h1").text.strip).to eq("Музыка для MafHost")
      end

      it "renders the intro" do
        expect(document.at_css("#help-body [data-part='intro']").text.strip)
          .to start_with("Сайт следит за одним вашим плейлистом в YouTube и сообщает MafHost, какие треки в нём появились и какие пропали.")
      end

      it "renders the seven numbered sections in order" do
        expect(section_headings.map { |heading| heading.text.strip })
          .to eq([ "1. Подключите YouTube", "2. Выберите плейлист", "3. Подключите MafHost", "4. Что делает MafHost",
                   "5. Уведомления", "6. Что показывает панель", "7. Отключение" ])
      end

      it "anchors the sections by their key" do
        expect(section_headings.map { |heading| heading["id"] }).to eq(%w[connect playlist mafhost sync notifications states disconnect])
      end

      it "lists the sections in the contents" do
        expect(contents_links.map { |link| link["href"] }).to eq(%w[#connect #playlist #mafhost #sync #notifications #states #disconnect])
      end

      it "links to the music panel and the API tokens of the profile" do
        expect(document.css("#help-body a").map { |link| [ link.text, link["href"] ] })
          .to eq([ [ "Профиль", edit_profile_path(anchor: "music") ], [ "профиле → «Токены API»", edit_profile_path(anchor: "api-tokens") ] ])
      end

      it "numbers the connection and playlist steps" do
        expect(document.css("#help-body ol").map { |list| list.css("li").size }).to eq([ 3, 2 ])
      end

      it "describes what MafHost does with each change, every notification and every panel state in tables" do
        expect(table_rows).to eq([
          [ "Трек добавлен в плейлист", "Трек убран из плейлиста", "Трек удалён в MafHost" ],
          [ "В плейлисте появились или пропали треки", "Треки ждут загрузки", "Нужно переподключить YouTube",
            "Плейлист не обновляется сутки", "Трек не удалось убрать из плейлиста" ],
          [ "YouTube не подключён", "Плейлист не выбран", "Плейлист выбран", "Не удалось прочитать плейлист", "Нужно переподключить" ]
        ])
      end

      it "says MafHost registers for pushes that carry only counts" do
        expect(document.at_css("h2#notifications + p").text).to eq(
          "MafHost регистрируется на сайте для push-уведомлений, и сайт сам сообщает ему, что произошло. " \
          "В push-уведомлении только числа, без названий треков: подробности MafHost забирает по API."
        )
      end

      it "says when each notification comes, with the daily reminder of tracks to download" do
        expect(notification_rows).to eq([
          [ "В плейлисте появились или пропали треки", "После проверки, которая нашла изменения: сколько треков добавлено и сколько убрано." ],
          [ "Треки ждут загрузки",
            "Раз в день: сколько треков плейлиста ещё нет в библиотеке MafHost. Приходит, только если MafHost уже сообщил сайту, " \
            "какие треки у него есть, и каждому подключённому MafHost отдельно." ],
          [ "Нужно переподключить YouTube", "Один раз, когда Google перестаёт принимать доступ сайта." ],
          [ "Плейлист не обновляется сутки", "Один раз, если плейлист не удаётся прочитать сутки." ],
          [ "Трек не удалось убрать из плейлиста", "Только в Telegram, с названием трека: удалите его в YouTube вручную." ]
        ])
      end

      it "explains the Telegram fallback and that the bot has to be started" do
        expect(document.at_css("#notifications-rows + [data-part='telegram']").text.squish).to eq(
          "Если push-уведомление не дошло ни до одного MafHost — MafHost не подключён, push в нём не включён или не прошёл, — " \
          "сайт пишет вам в Telegram от бота клуба. Push, который не прошёл из-за сбоя, сайт пробует отправить ещё через 1 и 5 минут " \
          "и только потом пишет в Telegram. Сообщение дойдёт, если администратор связал ваш Telegram-аккаунт с вашим профилем " \
          "на сайте и вы начали диалог с ботом (кнопка «Запустить» или Start). Иначе сайт написать вам не сможет."
        )
      end

      it "asks for the YouTube video id in the downloaded file name" do
        expect(document.at_css("#help-body table.vm-table td:not(.font-medium)").text.strip)
          .to include("В имени файла должен быть id видео в YouTube: по нему MafHost узнаёт трек.")
      end

      it "asks for the site's API token without assuming the live protocol" do
        expect(main.text.squish).to include("MafHost получает плейлист через API сайта по токену API. " \
                                            "Если вы ведёте живой протокол из MafHost, подойдёт тот же токен.")
      end

      it "renders the closing paragraph" do
        expect(main.text).to include(I18n.t("help.pages.music-sync.disconnect"))
      end
    end

    context "with the live protocol toggle off" do
      before { get help_path(slug: "live-protocol") }

      it "returns not found" do
        expect(response).to have_http_status(:not_found)
      end
    end

    context "with an unknown page" do
      before { get help_path(slug: "nonexistent-page") }

      it "returns not found" do
        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "page content" do
    def page_texts(node)
      case node
      when Hash then node.values.flat_map { |value| page_texts(value) }
      when Array then node.flat_map { |value| page_texts(value) }
      # A text with a link or code in it is checked around the interpolated part.
      else node.to_s.split(/%\{\w+\}/).map(&:squish)
      end
    end

    before do
      toggle("game_breakdown")
      toggle("live_protocol")
      toggle("music_sync")
    end

    HelpController::PAGES.each do |slug|
      context "with the #{slug} page" do
        let(:page_text) { main.text.squish }
        let(:missing_texts) do
          page_texts(I18n.t("help.pages.#{slug}").except(:title, :summary)).reject { |text| page_text.include?(text) }
        end

        before { get help_path(slug:) }

        it "renders every text the page has in the locale file" do
          expect(missing_texts).to be_empty
        end
      end
    end
  end
end
