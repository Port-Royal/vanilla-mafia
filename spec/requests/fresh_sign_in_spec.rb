require "rails_helper"

# spec/support/fresh_sign_in.rb: the request after sign_in sees the user as stored in the database, not the object
# handed to sign_in (for a let_it_be user, that object is shared by every example and keeps in-memory changes).
RSpec.describe FreshSignIn do
  let_it_be(:editor, reload: true) { create(:user, :editor, notify_on_news_draft: true) }

  let(:checkbox) { response.parsed_body.at_css("input[type='checkbox'][name='user[notify_on_news_draft]']") }

  context "when the signed-in object was changed in memory only" do
    before do
      editor.notify_on_news_draft = false
      sign_in editor
      get edit_notification_settings_path
    end

    it "renders the value stored in the database" do
      expect(checkbox["checked"]).to eq("checked")
    end
  end

  context "when the database changes after sign_in" do
    before do
      sign_in editor
      User.where(id: editor.id).update_all(notify_on_news_draft: false)
      get edit_notification_settings_path
    end

    it "renders the value stored when the request arrives" do
      expect(checkbox["checked"]).to be_nil
    end
  end

  context "when the user is not in the database" do
    let(:unsaved_user) { build(:user) }

    before do
      sign_in unsaved_user
      get root_path
    end

    it "serves the request" do
      expect(response).to have_http_status(:ok)
    end

    it "signs in the object itself, as Devise does" do
      expect(controller.current_user).to equal(unsaved_user)
    end
  end
end
