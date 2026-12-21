require "rails_helper"

RSpec.describe PodcastFeedTokenAuthentication do
  let(:controller_class) do
    Class.new(ApplicationController) do
      include PodcastFeedTokenAuthentication

      def index
        head :ok
      end
    end
  end

  let(:controller) { controller_class.new }
  let(:params) { ActionController::Parameters.new(token: token_value) }

  let_it_be(:subscriber) { create(:user, :subscriber) }
  let_it_be(:subscriber_token) { create(:podcast_feed_token, user: subscriber) }

  describe "callbacks" do
    let(:before_filters) do
      controller_class._process_action_callbacks.select { |callback| callback.kind == :before }.map(&:filter)
    end

    it "registers the token check as a before_action" do
      expect(before_filters).to include(:authenticate_via_token!)
    end
  end

  describe "#authenticate_via_token!" do
    before do
      allow(controller).to receive(:head)
      allow(controller).to receive(:params).and_return(params)
    end

    context "when the token is missing" do
      let(:params) { ActionController::Parameters.new }

      it "returns unauthorized" do
        controller.send(:authenticate_via_token!)
        expect(controller).to have_received(:head).with(:unauthorized)
      end
    end

    context "when the token is unknown" do
      let(:token_value) { "unknown" }

      it "returns unauthorized" do
        controller.send(:authenticate_via_token!)
        expect(controller).to have_received(:head).with(:unauthorized)
      end
    end

    context "when the token is revoked" do
      let(:revoked_token) { create(:podcast_feed_token, user: create(:user, :subscriber), revoked_at: 1.day.ago) }
      let(:token_value) { revoked_token.token }

      it "returns unauthorized" do
        controller.send(:authenticate_via_token!)
        expect(controller).to have_received(:head).with(:unauthorized)
      end
    end

    context "when the token owner has neither a subscriber nor an admin grant" do
      let(:judge_token) { create(:podcast_feed_token, user: create(:user, :judge)) }
      let(:token_value) { judge_token.token }

      it "returns unauthorized" do
        controller.send(:authenticate_via_token!)
        expect(controller).to have_received(:head).with(:unauthorized)
      end
    end

    context "when the token owner is a subscriber" do
      let(:token_value) { subscriber_token.token }

      it "does not block access" do
        controller.send(:authenticate_via_token!)
        expect(controller).not_to have_received(:head)
      end
    end

    context "when the token owner is an admin" do
      let(:admin_token) { create(:podcast_feed_token, user: create(:user, :admin)) }
      let(:token_value) { admin_token.token }

      it "does not block access" do
        controller.send(:authenticate_via_token!)
        expect(controller).not_to have_received(:head)
      end
    end
  end
end
