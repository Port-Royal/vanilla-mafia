require "rails_helper"

RSpec.describe Music::Fcm do
  describe ".service_account" do
    subject(:account) { described_class.service_account }

    let_it_be(:key) { OpenSSL::PKey::RSA.new(2048) }

    let(:config) { Rails.application.config.x.music }
    let(:json) { { type: "service_account", project_id: "other", client_email: "push@vm-music.iam.gserviceaccount.com", private_key: key.to_pem } }
    let(:project_id) { "vm-music" }
    let(:service_account) { json.to_json }

    around do |example|
      saved = [ config.fcm_project_id, config.fcm_service_account ]
      example.run
    ensure
      config.fcm_project_id, config.fcm_service_account = saved
    end

    before do
      config.fcm_project_id = project_id
      config.fcm_service_account = service_account
    end

    context "with the JSON key as a string" do
      it "reads the project from the config and the account from the key" do
        expect(account).to have_attributes(project_id: "vm-music", client_email: "push@vm-music.iam.gserviceaccount.com")
      end

      it "reads the private key" do
        expect(account.private_key.to_pem).to eq(key.to_pem)
      end
    end

    context "with the key written as YAML" do
      let(:service_account) { json }

      it "reads it the same" do
        expect([ account.client_email, account.private_key.to_pem ]).to eq([ "push@vm-music.iam.gserviceaccount.com", key.to_pem ])
      end
    end

    context "with a key that is not JSON" do
      let(:service_account) { "{ not json" }

      it "raises a credentials error" do
        expect { account }.to raise_error(Music::Fcm::CredentialsError, "service account: JSON::ParserError")
      end
    end

    context "with a key without a client email" do
      let(:service_account) { json.except(:client_email).to_json }

      it "raises a credentials error" do
        expect { account }.to raise_error(Music::Fcm::CredentialsError, "service account: KeyError")
      end
    end

    context "with a private key that cannot be read" do
      let(:service_account) { json.merge(private_key: "not a key").to_json }

      it "raises a credentials error" do
        expect { account }.to raise_error(Music::Fcm::CredentialsError, "service account: OpenSSL::PKey::PKeyError")
      end
    end

    context "without a project id" do
      let(:project_id) { nil }

      it { is_expected.to be_nil }
    end

    context "without a service account" do
      let(:service_account) { "" }

      it { is_expected.to be_nil }
    end
  end
end
