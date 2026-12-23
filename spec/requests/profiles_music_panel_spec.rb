require "rails_helper"

RSpec.describe "Profile music panel", :youtube_oauth do
  let_it_be(:judge) { create(:user, :judge, player: create(:player)) }

  let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: true) }
  let(:current_user) { judge }
  let(:panel) { css_select("#music").first }
  let(:list_url) { "https://www.googleapis.com/youtube/v3/playlists?part=snippet,contentDetails&mine=true&maxResults=50" }
  let(:playlists) do
    [
      { id: "PL1", snippet: { title: "Вечер мафии" }, contentDetails: { itemCount: 142 } },
      { id: "PL2", snippet: { title: "Фон для ночи" }, contentDetails: { itemCount: 37 } },
      { id: "PL3", snippet: { title: "Финалы" }, contentDetails: { itemCount: 1 } }
    ]
  end
  let!(:list_request) { stub_request(:get, list_url).to_return(status: 200, body: { items: playlists }.to_json) }
  let(:connect_form) { panel.at_css("form[action='#{profile_music_youtube_path}'][method='post'][data-turbo='false']") }
  let(:pick_form) { panel.at_css("form[action='#{profile_music_youtube_playlist_path}']") }
  let(:disconnect_form) { panel.at_css("form[action='#{profile_music_youtube_path}'][data-turbo-confirm]") }
  let(:panel_order) do
    css_select("form[action='#{datetime_format_path}'], #music, #api-tokens").map { |node| node["id"] || "datetime" }
  end

  before do
    travel_to Time.utc(2026, 12, 22, 14, 30)
    sign_in current_user
  end

  after { travel_back }

  def texts(selector)
    panel.css(selector).map { |node| node.text.squish }
  end

  context "when not connected" do
    before do
      create(:feature_toggle, key: "live_protocol", enabled: true)
      get edit_profile_path
    end

    it "titles the panel" do
      expect(panel.at_css("h2").text.strip).to eq("Музыка для MafHost")
    end

    it "places the panel between the date format and the API tokens" do
      expect(panel_order).to eq(%w[datetime music api-tokens])
    end

    it "explains the feature" do
      expect(panel.at_css("h2 + p").text.squish).to eq(
        "Подключите YouTube и выберите плейлист: MafHost будет скачивать из него новые треки и удалять те, что вы уберёте. Как это работает"
      )
    end

    it "links to the music sync help page" do
      expect(panel.at_css("h2 + p a")["href"]).to eq(help_path(slug: "music-sync"))
    end

    it "offers to connect YouTube outside Turbo" do
      expect(connect_form.at_css("button").text.strip).to eq("Подключить YouTube")
    end

    it "says what Google will ask for" do
      expect(texts("p").last).to eq("Откроется страница Google. Сайт попросит доступ к вашему YouTube, чтобы читать плейлист и удалять из него треки.")
    end

    it "does not call YouTube" do
      expect(list_request).not_to have_been_requested
    end

    it "offers no disconnect" do
      expect(panel.css("input[name='_method'][value='delete']")).to be_empty
    end
  end

  # The music sync help page goes with the music_sync toggle, not with the live protocol of the MafHost page.
  context "when the MafHost help page is off with the live protocol" do
    before { get edit_profile_path }

    it "still links to the music sync help page" do
      expect(panel.at_css("h2 + p a")).to have_attributes(text: "Как это работает")
        .and(satisfy { |link| link["href"] == help_path(slug: "music-sync") })
    end

    it "links the token panel to no help page" do
      expect(css_select("#api-tokens a[href='#{help_path(slug: "mafhost")}']")).to be_empty
    end
  end

  context "when the music sync help page is not available" do
    before do
      allow(HelpController).to receive(:page_available?).and_call_original
      allow(HelpController).to receive(:page_available?).with("music-sync").and_return(false)
      get edit_profile_path
    end

    it "keeps the explanation" do
      expect(panel.at_css("h2 + p").text.squish).to eq(
        "Подключите YouTube и выберите плейлист: MafHost будет скачивать из него новые треки и удалять те, что вы уберёте."
      )
    end

    it "links to no help page" do
      expect(panel.css("a")).to be_empty
    end
  end

  context "when connected without a followed playlist" do
    let!(:source) do
      create(:music_source, user: judge, account_name: "Ведущий Иван").tap { it.update_column(:state_changed_at, Time.utc(2026, 12, 21, 9)) }
    end

    before { get edit_profile_path }

    it "asks to pick a playlist" do
      expect(panel.at_css("h2 + p").text.squish).to eq("Выберите плейлист, за которым будет следить MafHost. Как это работает")
    end

    it "links to the music sync help page" do
      expect(panel.at_css("h2 + p a")["href"]).to eq(help_path(slug: "music-sync"))
    end

    it "names the account" do
      expect(texts(".font-semibold")).to include("YouTube · Ведущий Иван")
    end

    it "says since when it is connected" do
      expect(texts(".text-\\[11px\\]")).to include("подключён 21.12.2026")
    end

    it "marks it connected" do
      expect(texts(".vm-pill--gold")).to eq([ "подключён" ])
    end

    it "lists the playlists with their track counts" do
      expect(texts("select[name='external_id'] option")).to eq([ "Вечер мафии · 142 трека", "Фон для ночи · 37 треков", "Финалы · 1 трек" ])
    end

    it "submits the playlist ids" do
      expect(panel.css("select[name='external_id'] option").map { |option| option["value"] }).to eq(%w[PL1 PL2 PL3])
    end

    it "picks through PATCH" do
      expect(pick_form.at_css("input[name='_method'][value='patch']")).to be_present
    end

    it "labels the select" do
      expect(panel.at_css("label[for='external_id']").text.strip).to eq("Плейлист")
    end

    it "labels the follow button" do
      expect(panel.at_css("form[action='#{profile_music_youtube_playlist_path}'] button").text.strip).to eq("Следить за плейлистом")
    end

    it "offers to disconnect with a confirmation" do
      expect([ disconnect_form.at_css("input[name='_method']")["value"], disconnect_form.at_css("button").text.strip,
               disconnect_form["data-turbo-confirm"] ]).to eq([
        "delete", "Отключить YouTube",
        "Отключить YouTube? Сайт перестанет следить за плейлистом, а MafHost больше не получит изменений. Сам плейлист в YouTube не изменится."
      ])
    end

    it "offers no connect button" do
      expect(panel.css("form[action='#{profile_music_youtube_path}'][method='post']:not([data-turbo-confirm])")).to be_empty
    end

    context "when the account has no playlists" do
      let(:playlists) { [] }

      it "says so" do
        expect(panel.text).to include("В этом аккаунте нет плейлистов. Создайте плейлист в YouTube и обновите страницу.")
      end

      it "renders no select" do
        expect(panel.css("select")).to be_empty
      end
    end
  end

  context "when YouTube does not answer the playlist list" do
    let!(:source) { create(:music_source, user: judge) }
    let!(:list_request) { stub_request(:get, list_url).to_return(status: 503, body: "") }

    before { get edit_profile_path }

    it "renders the page" do
      expect(response).to have_http_status(:ok)
    end

    it "says the list is unavailable" do
      expect(panel.text).to include("Не удалось получить список плейлистов из YouTube. Обновите страницу позже.")
    end

    it "renders no select" do
      expect(panel.css("select")).to be_empty
    end
  end

  context "when Google refuses the grant while listing" do
    let!(:source) { create(:music_source, user: judge, access_token_expires_at: nil) }

    before do
      stub_request(:post, "https://oauth2.googleapis.com/token").to_return(status: 400, body: { error: "invalid_grant" }.to_json)
      get edit_profile_path
    end

    it "marks the source for a reconnect" do
      expect(source.reload).to be_needs_reconnect
    end

    it "shows the reconnect state" do
      expect(texts(".vm-pill--alert")).to eq([ "нужно переподключить" ])
    end
  end

  context "when a playlist is followed" do
    let!(:source) { create(:music_source, user: judge) }
    let!(:playlist) do
      create(:music_playlist, music_source: source, external_id: "PL1", title: "Вечер мафии", last_synced_at: Time.utc(2026, 12, 22, 14, 20))
    end
    let(:box) { panel.at_css(".border-line.rounded-lg") }

    before { get edit_profile_path }

    it "says how often it is checked" do
      expect(panel.at_css("h2 + p").text.squish).to eq("Плейлист проверяется каждые 20 минут. Как это работает")
    end

    it "links to the music sync help page" do
      expect(panel.at_css("h2 + p a")["href"]).to eq(help_path(slug: "music-sync"))
    end

    it "shows the followed playlist" do
      expect(box.css("span, p").map { |node| node.text.squish }).to eq([ "Плейлист", "Вечер мафии", "последняя синхронизация: сегодня в 14:20" ])
    end

    it "offers the other playlists under a disclosure" do
      expect(panel.css("details select option").map { |option| option.text.squish }).to eq([ "Фон для ночи · 37 треков", "Финалы · 1 трек" ])
    end

    it "labels the disclosure" do
      expect(panel.at_css("details summary").text.strip).to eq("Сменить плейлист")
    end

    it "labels the follow button" do
      expect(panel.at_css("details button.vm-btn--ghost").text.strip).to eq("Следить за этим")
    end

    it "shows no failure" do
      expect(panel.css(".bg-alert-soft")).to be_empty
    end

    context "when synced yesterday" do
      let!(:playlist) { create(:music_playlist, music_source: source, last_synced_at: Time.utc(2026, 12, 21, 23, 40)) }

      it "says yesterday" do
        expect(box.text.squish).to include("последняя синхронизация: вчера в 23:40")
      end
    end

    context "when synced earlier" do
      let!(:playlist) { create(:music_playlist, music_source: source, last_synced_at: Time.utc(2026, 12, 19, 8, 5)) }

      it "gives the date and time" do
        expect(box.text.squish).to include("последняя синхронизация: 19.12.2026 08:05")
      end
    end

    context "when never synced" do
      let!(:playlist) { create(:music_playlist, music_source: source, last_synced_at: nil) }

      it "says it has not synced yet" do
        expect(box.text.squish).to include("ещё не синхронизировался")
      end
    end

    context "when the account has only that playlist" do
      let(:playlists) { [ { id: "PL1", snippet: { title: "Вечер мафии" }, contentDetails: { itemCount: 3 } } ] }

      it "offers no change" do
        expect(panel.css("details")).to be_empty
      end
    end
  end

  context "when the last read failed" do
    let!(:source) { create(:music_source, user: judge) }
    let!(:playlist) do
      create(:music_playlist, music_source: source, last_synced_at: Time.utc(2026, 12, 21, 23, 40),
                              last_read_failed_at: Time.utc(2026, 12, 22, 14, 20), last_read_error:)
    end
    let(:last_read_error) { "playlist_not_found" }
    let(:alert) { panel.at_css("[role='status'].bg-alert-soft") }

    before { get edit_profile_path }

    it "titles the failure" do
      expect(alert.at_css(".font-semibold").text.strip).to eq("Не удалось прочитать плейлист")
    end

    it "links to the music sync help page" do
      expect(panel.at_css("h2 + p a")["href"]).to eq(help_path(slug: "music-sync"))
    end

    it "explains a missing playlist" do
      expect(alert.at_css(".text-xs").text.squish).to eq("Плейлист не найден или больше недоступен этому аккаунту. Выберите другой или проверьте его в YouTube.")
    end

    it "says when it failed" do
      expect(alert.at_css(".text-\\[11px\\]").text.strip).to eq("сегодня в 14:20")
    end

    it "keeps the danger colours of the app" do
      expect(alert["class"]).to include("text-alert-ink", "rounded-lg", "p-3.5")
    end

    context "with the quota used up" do
      let(:last_read_error) { "quota_exceeded" }

      it "says when the quota resets" do
        expect(alert.at_css(".text-xs").text.squish).to eq("Дневная квота YouTube исчерпана. Повторим после 08:00.")
      end
    end

    %w[transient rate_limited incomplete_read network_error invalid_response].each do |code|
      context "with #{code}" do
        let(:last_read_error) { code }

        it "says YouTube did not answer" do
          expect(alert.at_css(".text-xs").text.squish).to eq("YouTube не ответил. Повторим при следующей проверке.")
        end
      end
    end

    context "with the quota used up and no failure time" do
      let!(:playlist) do
        create(:music_playlist, music_source: source, last_read_failed_at: nil, last_read_error: "quota_exceeded")
      end

      it "says when the quota resets next" do
        expect(alert.at_css(".text-xs").text.squish).to eq("Дневная квота YouTube исчерпана. Повторим после 08:00.")
      end
    end

    context "with another error" do
      let(:last_read_error) { "forbidden" }

      it "names the error code" do
        expect(alert.at_css(".text-xs").text.squish).to eq("YouTube ответил ошибкой (forbidden). Повторим при следующей проверке.")
      end
    end
  end

  context "when the source needs a reconnect" do
    let!(:source) do
      create(:music_source, :needs_reconnect, user: judge, account_name: "Ведущий Иван")
        .tap { it.update_column(:state_changed_at, Time.utc(2026, 12, 22, 3)) }
    end
    let!(:playlist) { create(:music_playlist, music_source: source) }

    before { get edit_profile_path }

    it "marks it" do
      expect(texts(".vm-pill--alert")).to eq([ "нужно переподключить" ])
    end

    it "offers only the help link under the title" do
      expect(panel.at_css("h2 + p").text.squish).to eq("Как это работает")
    end

    it "links to the music sync help page" do
      expect(panel.at_css("h2 + p a")["href"]).to eq(help_path(slug: "music-sync"))
    end

    context "when the music sync help page is not available" do
      before do
        allow(HelpController).to receive(:page_available?).and_call_original
        allow(HelpController).to receive(:page_available?).with("music-sync").and_return(false)
        get edit_profile_path
      end

      it "leaves no empty line under the title" do
        expect(panel.at_css("h2 + p")).to be_nil
      end
    end

    it "says since when the access is lost" do
      expect(texts(".text-\\[11px\\]")).to include("доступ потерян 22.12.2026")
    end

    it "explains what stopped" do
      expect(panel.text.squish).to include(
        "Google больше не принимает доступ сайта: пароль сменён или доступ отозван. Синхронизация и удаление треков стоят, " \
        "пока вы не подключите аккаунт снова. Плейлист и история сохранены."
      )
    end

    it "offers to reconnect outside Turbo" do
      expect(connect_form.at_css("button").text.strip).to eq("Переподключить YouTube")
    end

    it "offers to disconnect" do
      expect(panel.at_css("form[data-turbo-confirm] button").text.strip).to eq("Отключить YouTube")
    end

    it "does not call YouTube" do
      expect(list_request).not_to have_been_requested
    end

    it "shows no playlist picker" do
      expect(panel.css("select")).to be_empty
    end
  end

  context "without the OAuth client configured" do
    before do
      Rails.application.config.x.music.youtube_client_id = nil
    end

    context "when not connected" do
      before { get edit_profile_path }

      it "hides the panel" do
        expect(panel).to be_nil
      end
    end

    context "when the source needs a reconnect" do
      let!(:source) { create(:music_source, :needs_reconnect, user: judge) }

      before { get edit_profile_path }

      it "keeps the panel" do
        expect(panel).to be_present
      end

      it "offers no reconnect" do
        expect(panel.css("form[data-turbo='false']")).to be_empty
      end
    end
  end

  context "when the music_sync toggle is off" do
    let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: false) }
    let!(:source) { create(:music_source, user: judge) }

    before { get edit_profile_path }

    it "hides the panel" do
      expect(panel).to be_nil
    end

    it "does not call YouTube" do
      expect(list_request).not_to have_been_requested
    end
  end

  context "when the user is not a judge" do
    let(:current_user) { create(:user, player: create(:player)) }

    before { get edit_profile_path }

    it "hides the panel" do
      expect(panel).to be_nil
    end
  end

  context "with the English locale" do
    let(:current_user) { create(:user, :judge, locale: "en", player: create(:player)) }
    let!(:source) { create(:music_source, user: current_user) }

    before { get edit_profile_path }

    it "titles the panel in English" do
      expect(panel.at_css("h2").text.strip).to eq("Music for MafHost")
    end

    it "counts the tracks in English" do
      expect(texts("select option")).to eq([ "Вечер мафии · 142 tracks", "Фон для ночи · 37 tracks", "Финалы · 1 track" ])
    end
  end

  context "when the profile update fails" do
    let!(:source) { create(:music_source, user: judge) }

    before { patch profile_path, params: { player: { name: "" } } }

    it "still renders the panel" do
      expect(panel).to be_present
    end
  end

  describe "API tokens panel with music access only" do
    before { get edit_profile_path }

    it "renders the token panel" do
      expect(css_select("#api-tokens")).to be_present
    end

    it "offers to create a token" do
      expect(css_select("#api-tokens form[action='#{profile_api_tokens_path}']")).to be_present
    end
  end
end
