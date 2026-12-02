require "rails_helper"

RSpec.describe "devise/shared/_flash" do
  before do
    flash[:notice] = "Saved"
    flash[:api_token] = { "id" => 1, "value" => "vm_pat_secret" }
    render
  end

  it "renders text messages" do
    expect(rendered).to include("Saved")
  end

  it "does not render structured entries" do
    expect(rendered).not_to include("vm_pat_secret")
  end

  it "renders one message box" do
    expect(rendered.scan("<div").size).to eq(1)
  end
end
