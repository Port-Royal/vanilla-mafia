# frozen_string_literal: true

require "rails_helper"

RSpec.describe Avo::Actions::EditProtocol do
  subject(:action) { described_class.new }

  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:game) { create(:game) }

  before do
    Avo::Current.user = admin
    Avo::Current.view_context = ApplicationController.new.tap { |controller| controller.request = ActionDispatch::TestRequest.create }.view_context
  end

  describe "#handle" do
    before { action.handle(records: [ game ]) }

    it "redirects to the judge protocol editor of the game" do
      expect(action.response).to include(type: :redirect, path: "/judge/protocols/#{game.to_param}/edit")
    end

    # A 303 makes the browser follow the action's POST with a GET to the editor.
    it "redirects with 303 See Other" do
      expect(action.response[:redirect_args]).to eq(status: :see_other)
    end

    it "sets no message" do
      expect(action.response[:messages]).to be_empty
    end
  end

  # The action is shown on a game's page only, so it has one record; with more, the first one wins.
  context "when several games are passed" do
    let_it_be(:other_game) { create(:game) }

    before { action.handle(records: [ game, other_game ]) }

    it "opens the protocol of the first one" do
      expect(action.response[:path]).to eq("/judge/protocols/#{game.to_param}/edit")
    end
  end

  # The way Avo's actions controller runs it: the context arguments come along with the records.
  describe "#handle_action" do
    before do
      action.handle_action(
        fields: ActionController::Parameters.new,
        current_user: admin,
        resource: Avo::Resources::Game.new(record: game),
        query: [ game ],
        request: nil
      )
    end

    it "redirects to the judge protocol editor of the game" do
      expect(action.response).to include(type: :redirect, path: "/judge/protocols/#{game.to_param}/edit")
    end
  end

  describe "options" do
    it "runs without a confirmation modal" do
      expect(described_class.confirmation).to be(false)
    end

    it "has a Russian name" do
      expect(described_class.name).to eq("Редактировать протокол")
    end
  end

  describe "visibility" do
    subject(:action) { described_class.new(view: view, resource: Avo::Resources::Game.new(record: game)) }

    context "when a game is shown" do
      let(:view) { :show }

      it { expect(action.visible_in_view).to be(true) }
    end

    %i[index edit new].each do |hidden_view|
      context "when on the #{hidden_view} view" do
        let(:view) { hidden_view }

        it { expect(action.visible_in_view).to be(false) }
      end
    end
  end

  # Avo lets in admins only, and the action adds no rule of its own. The editor it opens is behind the judge
  # namespace's own check, which every admin passes.
  describe "authorization" do
    subject(:action) { described_class.new(view: :show, resource: Avo::Resources::Game.new(record: game)) }

    it "adds no rule of its own to Avo's admin-only access" do
      expect(action.authorized?).to be(true)
    end

    it "sends the admin to an editor the admin may open" do
      expect(admin.can_manage_protocols?).to be(true)
    end
  end
end
