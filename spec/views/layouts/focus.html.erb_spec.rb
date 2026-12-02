require "rails_helper"

RSpec.describe "layouts/focus" do
  context "with only a structured flash entry" do
    before do
      flash[:api_token] = { "id" => 1, "value" => "vm_pat_secret" }
      render template: "layouts/focus"
    end

    it "shows no toast" do
      expect(rendered).not_to include("focus-toast")
    end
  end

  context "with a text message" do
    before do
      flash[:notice] = "Saved"
      render template: "layouts/focus"
    end

    it "shows the toast" do
      expect(rendered).to include("focus-toast")
    end
  end
end
