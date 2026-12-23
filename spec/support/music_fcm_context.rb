# FCM configured with a throwaway service account key; the OAuth token endpoint answers an access token.
RSpec.shared_context "with FCM configured" do
  let_it_be(:fcm_key) { OpenSSL::PKey::RSA.new(2048) }

  let(:fcm_account) do
    Music::Fcm::ServiceAccount.new(project_id: "vm-music", client_email: "push@vm-music.iam.gserviceaccount.com", private_key: fcm_key)
  end
  let(:fcm_send_url) { "https://fcm.googleapis.com/v1/projects/vm-music/messages:send" }

  before do
    Music::Fcm::AccessToken.reset!
    allow(Music::Fcm).to receive(:service_account).and_return(fcm_account)
    stub_request(:post, "https://oauth2.googleapis.com/token")
      .to_return(status: 200, body: { access_token: "fcm-access", expires_in: 3599, token_type: "Bearer" }.to_json,
                 headers: { "Content-Type" => "application/json" })
  end
end
