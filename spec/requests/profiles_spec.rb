require "rails_helper"

RSpec.describe ProfilesController do
  describe "GET /profile/edit" do
    context "when user is not signed in" do
      before { get edit_profile_path }

      it "redirects to sign in" do
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when user has no claimed player" do
      let_it_be(:user) { create(:user) }

      before do
        sign_in user
        get edit_profile_path
      end

      it "redirects to root" do
        expect(response).to redirect_to(root_path)
      end

      it "sets an alert flash" do
        expect(flash[:alert]).to eq(I18n.t("profiles.errors.no_claimed_player"))
      end
    end

    context "when user has a claimed player" do
      let_it_be(:player) { create(:player, name: "Алексей") }
      let_it_be(:user) { create(:user, player: player) }

      before do
        sign_in user
        get edit_profile_path
      end

      it "returns success" do
        expect(response).to have_http_status(:ok)
      end

      it "renders the edit form" do
        expect(response.body).to include(I18n.t("profiles.edit.title"))
      end

      it "renders the player name in the form" do
        expect(response.body).to include("Алексей")
      end

      it "renders default photo for player without uploaded picture" do
        expect(response.body).to include(Player::DEFAULT_PHOTO_PATH)
      end

      it "does not render the comment field" do
        assert_select "textarea[name='player[comment]']", count: 0
      end

      it "renders the bio field" do
        assert_select "textarea[name='player[bio]']"
      end

      it "renders the datetime format selector with all three options" do
        assert_select "input[type='radio'][name='datetime_format']", count: User.datetime_formats.size
      end

      it "marks the user's current datetime format as checked" do
        assert_select "input[type='radio'][name='datetime_format'][value='european_24h'][checked]"
      end
    end

    context "when admin has a claimed player" do
      let_it_be(:player) { create(:player, name: "Админ") }
      let_it_be(:admin) { create(:user, :admin, player: player) }

      before do
        sign_in admin
        get edit_profile_path
      end

      it "renders the comment field" do
        assert_select "textarea[name='player[comment]']"
      end
    end
  end

  describe "API tokens panel" do
    let_it_be(:player) { create(:player) }
    let_it_be(:judge) { create(:user, :judge, player:) }

    let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
    let(:current_user) { judge }
    let(:panel) { css_select("#api-tokens").first }

    before { sign_in current_user }

    context "when the judge has tokens" do
      let_it_be(:newer) do
        create(:api_token, user: judge, name: "Pixel 8 · стол 1", created_at: Time.utc(2026, 11, 28, 12),
                           last_used_at: Time.utc(2026, 11, 29, 18, 4))
      end
      let_it_be(:older) { create(:api_token, user: judge, name: "Планшет зала", created_at: Time.utc(2026, 11, 20, 12)) }
      let_it_be(:revoked) { create(:api_token, user: judge, name: "Старый телефон", revoked_at: 1.day.ago) }
      let_it_be(:foreign) { create(:api_token, name: "Чужой токен") }
      let(:rows) { css_select("#api-tokens li") }

      before { get edit_profile_path }

      it "titles the panel" do
        expect(panel.at_css("h2").text.strip).to eq("Токены API")
      end

      it "explains what tokens are for" do
        expect(panel.at_css("p").text.squish).to eq("Для MafHost и других приложений судьи. Один токен — одно устройство. Как подключить MafHost")
      end

      it "links the hint to the MafHost help page" do
        expect(panel.at_css("p a")).to have_attributes(text: "Как подключить MafHost").and(satisfy { |link| link["href"] == help_path(slug: "mafhost") })
      end

      it "lists the active tokens of the user, newest first" do
        expect(rows.map { |row| row.at_css(".font-semibold").text.strip }).to eq([ "Pixel 8 · стол 1", "Планшет зала" ])
      end

      it "shows when each token was created and used" do
        expect(rows.map { |row| row.at_css(".text-ink-muted").text.strip })
          .to eq([ "Создан 28.11.2026 · Использован 29.11.2026 18:04", "Создан 20.11.2026 · Не использовался" ])
      end

      it "revokes a token through DELETE" do
        expect(css_select("#api-tokens form[action='#{profile_api_token_path(newer)}'] input[name='_method'][value='delete']")).to be_present
      end

      it "labels the revoke button" do
        expect(css_select("#api-tokens form[action='#{profile_api_token_path(newer)}'] button").first.text.strip).to eq("Отозвать")
      end

      it "asks the browser to confirm the revocation" do
        expect(css_select("#api-tokens form[action='#{profile_api_token_path(newer)}']").first["data-turbo-confirm"])
          .to eq("Отозвать токен „Pixel 8 · стол 1“? Приложение с этим токеном перестанет работать.")
      end

      it "does not show the empty note" do
        expect(panel.text).not_to include("Токенов пока нет.")
      end

      it "shows no token value" do
        expect(css_select("#api-tokens [role='status']")).to be_empty
      end

      it "highlights no row" do
        expect(css_select("#api-tokens li.bg-gold-wash")).to be_empty
      end
    end

    context "when two tokens were created at the same moment" do
      let_it_be(:first) { create(:api_token, user: judge, name: "Первый", created_at: Time.utc(2026, 11, 20, 12)) }
      let_it_be(:second) { create(:api_token, user: judge, name: "Второй", created_at: Time.utc(2026, 11, 20, 12)) }

      before { get edit_profile_path }

      it "lists the later one first" do
        expect(css_select("#api-tokens li").map { |row| row["id"] }).to eq([ "api_token_#{second.id}", "api_token_#{first.id}" ])
      end
    end

    context "when no token was just created" do
      before { get edit_profile_path }

      it "lets the page be stored as usual" do
        expect(response.headers["Cache-Control"].to_s).not_to include("no-store")
      end
    end

    context "when the profile update fails" do
      let_it_be(:token) { create(:api_token, user: judge, name: "Pixel 8") }

      before { patch profile_path, params: { player: { name: "" } } }

      it "still renders the token panel" do
        expect(css_select("#api-tokens li##{ActionView::RecordIdentifier.dom_id(token)}")).to be_present
      end
    end

    context "when the judge has no active tokens" do
      before { get edit_profile_path }

      it "says there are no tokens" do
        expect(panel.text).to include("Токенов пока нет.")
      end

      it "renders no list" do
        expect(css_select("#api-tokens ul")).to be_empty
      end
    end

    context "with the create form" do
      before { get edit_profile_path }

      it "posts to the tokens of the profile" do
        expect(css_select("#api-tokens form[action='#{profile_api_tokens_path}'][method='post']")).to be_present
      end

      it "labels the device name field" do
        expect(css_select("#api-tokens label[for='api_token_name']").first.text.strip).to eq("Название устройства")
      end

      it "suggests a device name" do
        expect(css_select("#api-tokens input[name='api_token[name]']").first["placeholder"]).to eq("Например: Pixel 8 стол 1")
      end

      it "requires the name" do
        expect(css_select("#api-tokens input[name='api_token[name]'][required]")).to be_present
      end

      it "limits the name length" do
        expect(css_select("#api-tokens input[name='api_token[name]']").first["maxlength"]).to eq(ApiToken::NAME_MAX_LENGTH.to_s)
      end

      it "labels the create button" do
        expect(css_select("#api-tokens form[action='#{profile_api_tokens_path}'] [type='submit']").first["value"]).to eq("Создать токен")
      end
    end

    context "right after a token is created" do
      let_it_be(:older) { create(:api_token, user: judge, name: "Pixel 8 · стол 1", created_at: 2.days.ago) }
      let(:created) { judge.api_tokens.find_by!(name: "Pixel 9 · стол 2") }
      let(:status) { css_select("#api-tokens [role='status']").first }
      let(:value_field) { status.at_css("input[readonly][data-clipboard-target='source']") }

      before do
        post profile_api_tokens_path, params: { api_token: { name: "Pixel 9 · стол 2" } }
        follow_redirect!
      end

      it "names the created token" do
        expect(status.at_css(".font-semibold").text.strip).to eq("Токен «Pixel 9 · стол 2» создан")
      end

      it "tells to copy the value now" do
        expect(status.text).to include("Скопируйте его сейчас и вставьте в MafHost. Больше он показан не будет: если потеряете — отзовите и создайте новый.")
      end

      it "shows the value once" do
        expect(ApiToken.digest(value_field["value"])).to eq(created.token_digest)
      end

      it "labels the value field" do
        expect(value_field["aria-label"]).to eq("Токен")
      end

      it "copies the value with the clipboard controller" do
        expect(status["data-controller"]).to eq("clipboard")
      end

      it "labels the copy button" do
        expect(status.at_css("button[type='button'][data-action='click->clipboard#copy'][data-clipboard-target='button']").text.strip)
          .to eq("Скопировать")
      end

      it "highlights the new row" do
        expect(css_select("#api-tokens li.bg-gold-wash").map { |row| row["id"] }).to eq([ "api_token_#{created.id}" ])
      end

      it "keeps the page out of the Turbo cache" do
        expect(css_select("meta[name='turbo-cache-control'][content='no-cache']")).to be_present
      end

      context "when the page is reloaded" do
        before { get edit_profile_path }

        it "does not show the value again" do
          expect(css_select("#api-tokens [role='status']")).to be_empty
        end

        it "does not put the value in any flash box" do
          expect(response.body).not_to include("vm_pat_")
        end

        it "highlights no row" do
          expect(css_select("#api-tokens li.bg-gold-wash")).to be_empty
        end
      end
    end

    context "when the value is handed over" do
      before do
        post profile_api_tokens_path, params: { api_token: { name: "Pixel 9" } }
        follow_redirect!
      end

      it "does not render it in the generic flash box" do
        expect(css_select("#site-main > [role='status']")).to be_empty
      end

      it "forbids storing the page" do
        expect(response.headers["Cache-Control"]).to include("no-store")
      end
    end

    context "when the user has no protocol grant" do
      let_it_be(:plain) { create(:user, player: create(:player)) }
      let(:current_user) { plain }

      before { get edit_profile_path }

      it "does not render the panel" do
        expect(panel).to be_nil
      end
    end

    context "when the user lost the protocol grant with active tokens left" do
      let_it_be(:former_judge) { create(:user, player: create(:player)) }
      let_it_be(:left) { create(:api_token, user: former_judge, name: "Pixel 8") }
      let_it_be(:revoked) { create(:api_token, user: former_judge, revoked_at: 1.day.ago) }
      let(:current_user) { former_judge }

      before { get edit_profile_path }

      it "lists the active tokens" do
        expect(css_select("#api-tokens li").map { |row| row["id"] }).to eq([ "api_token_#{left.id}" ])
      end

      it "lets the user revoke them" do
        expect(css_select("#api-tokens form[action='#{profile_api_token_path(left)}'] input[name='_method'][value='delete']")).to be_present
      end

      it "does not offer to create a token" do
        expect(css_select("#api-tokens form[action='#{profile_api_tokens_path}']")).to be_empty
      end
    end

    context "when the live_protocol toggle is off" do
      let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: false) }

      before { get edit_profile_path }

      it "does not render the panel" do
        expect(panel).to be_nil
      end

      context "with an active token of the judge" do
        let_it_be(:token) { create(:api_token, user: judge) }

        it "lets the judge revoke it" do
          expect(css_select("#api-tokens form[action='#{profile_api_token_path(token)}']")).to be_present
        end

        it "does not offer to create a token" do
          expect(css_select("#api-tokens form[action='#{profile_api_tokens_path}']")).to be_empty
        end
      end
    end

    context "with the English locale" do
      let_it_be(:english) { create(:user, :judge, locale: "en", player: create(:player)) }
      let(:current_user) { english }

      before { get edit_profile_path }

      it "titles the panel in English" do
        expect(panel.at_css("h2").text.strip).to eq("API tokens")
      end

      it "links the hint to the MafHost help page in English" do
        expect(panel.at_css("p a").text.strip).to eq("How to connect MafHost")
      end
    end
  end

  describe "PATCH /profile" do
    context "when user is not signed in" do
      before { patch profile_path, params: { player: { name: "Новое имя" } } }

      it "redirects to sign in" do
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when user has no claimed player" do
      let_it_be(:user) { create(:user) }

      before do
        sign_in user
        patch profile_path, params: { player: { name: "Новое имя" } }
      end

      it "redirects to root" do
        expect(response).to redirect_to(root_path)
      end
    end

    context "when user has a claimed player" do
      let(:player) { create(:player, name: "Старое имя") }
      let(:user) { create(:user, player: player) }

      before { sign_in user }

      context "with valid params" do
        before { patch profile_path, params: { player: { name: "Новое имя", comment: "Привет", bio: "Моя биография" } } }

        it "updates the player" do
          expect(player.reload.name).to eq("Новое имя")
        end

        it "does not update the comment for non-admin" do
          expect(player.reload.comment).to be_nil
        end

        it "updates the bio" do
          expect(player.reload.bio).to eq("Моя биография")
        end

        it "redirects to player show page" do
          expect(response).to redirect_to(player_path(player))
        end

        it "sets a notice flash" do
          expect(flash[:notice]).to eq(I18n.t("profiles.update.success"))
        end
      end

      context "with invalid params" do
        before { patch profile_path, params: { player: { name: "" } } }

        it "does not update the player" do
          expect(player.reload.name).to eq("Старое имя")
        end

        it "re-renders the edit form" do
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "renders validation errors" do
          expect(response.body).to include(I18n.t("profiles.edit.title"))
        end
      end
    end

    context "when admin has a claimed player" do
      let(:player) { create(:player, name: "Админ") }
      let(:admin) { create(:user, :admin, player: player) }

      before { sign_in admin }

      it "updates the comment" do
        patch profile_path, params: { player: { comment: "Админский комментарий" } }
        expect(player.reload.comment).to eq("Админский комментарий")
      end
    end
  end
end
