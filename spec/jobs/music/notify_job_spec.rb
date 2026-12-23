require "rails_helper"

RSpec.describe Music::NotifyJob do
  include ActiveJob::TestHelper

  subject(:perform) { described_class.perform_now(user, message, **options) }

  let_it_be(:user) { create(:user, :judge) }
  let_it_be(:author) { create(:telegram_author, user:, telegram_user_id: 555_001) }
  let_it_be(:later_author) { create(:telegram_author, user:, telegram_user_id: 555_002) }
  let_it_be(:phone) { create(:music_device, api_token: create(:api_token, user:), fcm_token: "phone") }
  let_it_be(:tablet) { create(:music_device, api_token: create(:api_token, user:), fcm_token: "tablet") }
  let_it_be(:silent) { create(:music_device, api_token: create(:api_token, user:)) }
  let_it_be(:revoked) { create(:music_device, api_token: create(:api_token, user:, revoked_at: 1.minute.ago), fcm_token: "revoked") }
  let_it_be(:strangers) { create(:music_device, fcm_token: "stranger") }

  let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: true) }
  let(:message) { { "data" => { "type" => "music_missing", "count" => "3" }, "android" => { "priority" => "normal" }, "text" => "Ждут загрузки" } }
  let(:options) { {} }
  let(:results) { { phone.id => :sent, tablet.id => :sent } }
  let(:pushed) { [] }

  before do
    allow(Music::Fcm::Sender).to receive(:call) do |device, sent|
      pushed << [ device.id, sent ]
      results.fetch(device.id)
    end
    allow(Telegram::BotDmService).to receive(:call).and_return(true)
    allow(Rails.logger).to receive(:info)
  end

  context "with devices that take the push" do
    before { perform }

    it "pushes the message to every device of the user with a token and an active API token" do
      expect(pushed).to contain_exactly([ phone.id, message ], [ tablet.id, message ])
    end

    it "sends no DM" do
      expect(Telegram::BotDmService).not_to have_received(:call)
    end
  end

  context "when one device is reached" do
    let(:results) { { phone.id => :failed, tablet.id => :sent } }

    it "sends no DM" do
      perform
      expect(Telegram::BotDmService).not_to have_received(:call)
    end
  end

  context "when every push fails" do
    let(:results) { { phone.id => :failed, tablet.id => :failed } }

    it "sends the text to the user's first Telegram account" do
      perform
      expect(Telegram::BotDmService).to have_received(:call).with(chat_id: 555_001, text: "Ждут загрузки").once
    end
  end

  context "when a push breaks on one device" do
    before do
      allow(Rails.logger).to receive(:error)
      allow(Music::Fcm::Sender).to receive(:call) do |device, sent|
        pushed << [ device.id, sent ]
        raise ArgumentError, "bug" if device == phone

        results.fetch(device.id)
      end
    end

    it "still pushes to the other devices" do
      perform
      expect(pushed.map(&:first)).to eq([ phone.id, tablet.id ])
    end

    it "logs the error" do
      perform
      expect(Rails.logger).to have_received(:error)
        .with({ event: "music.notification.push_failed", user_id: user.id, device_id: phone.id, error: "ArgumentError: bug" }.to_json)
    end

    context "when no other device is reached" do
      let(:results) { { tablet.id => :failed } }

      it "sends the DM" do
        perform
        expect(Telegram::BotDmService).to have_received(:call).with(chat_id: 555_001, text: "Ждут загрузки")
      end

      it "does not try the broken device again" do
        expect { perform }.not_to have_enqueued_job(described_class)
      end
    end
  end

  context "when the message is for some devices" do
    let(:options) { { device_ids: [ tablet.id, silent.id, strangers.id ] } }

    it "pushes only to those of them that can be reached" do
      perform
      expect(pushed.map(&:first)).to eq([ tablet.id ])
    end
  end

  context "when no device has a token" do
    let(:options) { { device_ids: [ silent.id ] } }

    before { perform }

    it "pushes nothing" do
      expect(pushed).to be_empty
    end

    it "sends a DM" do
      expect(Telegram::BotDmService).to have_received(:call).with(chat_id: 555_001, text: "Ждут загрузки")
    end
  end

  context "when the message has no push" do
    let(:message) { { "text" => "Не удалось убрать" } }

    before { perform }

    it "pushes nothing" do
      expect(pushed).to be_empty
    end

    it "sends a DM" do
      expect(Telegram::BotDmService).to have_received(:call).with(chat_id: 555_001, text: "Не удалось убрать")
    end
  end

  context "when the user has no Telegram account" do
    let(:message) { { "text" => "Не удалось убрать" } }

    before do
      TelegramAuthor.where(user:).delete_all
      perform
    end

    it "sends no DM" do
      expect(Telegram::BotDmService).not_to have_received(:call)
    end

    it "logs it" do
      expect(Rails.logger).to have_received(:info).with({ event: "music.notification.unreachable", user_id: user.id }.to_json)
    end
  end

  context "when a push should be tried again" do
    let(:results) { { phone.id => :retry, tablet.id => :failed } }

    around { |example| freeze_time { example.run } }

    it "tries that device again in a minute" do
      expect { perform }.to have_enqueued_job(described_class)
        .with(user, message, device_ids: [ phone.id ], attempt: 2, reached: false).at(1.minute.from_now)
    end

    it "waits with the DM" do
      perform
      expect(Telegram::BotDmService).not_to have_received(:call)
    end

    context "when another device was reached" do
      let(:results) { { phone.id => :retry, tablet.id => :sent } }

      it "carries that over" do
        expect { perform }.to have_enqueued_job(described_class)
          .with(user, message, device_ids: [ phone.id ], attempt: 2, reached: true).at(1.minute.from_now)
      end
    end

    context "with the second attempt" do
      let(:options) { { device_ids: [ phone.id ], attempt: 2, reached: false } }

      it "tries again in five minutes" do
        expect { perform }.to have_enqueued_job(described_class)
          .with(user, message, device_ids: [ phone.id ], attempt: 3, reached: false).at(5.minutes.from_now)
      end
    end

    context "with the last attempt" do
      let(:options) { { device_ids: [ phone.id ], attempt: 3, reached: false } }

      it "gives up on the device" do
        expect { perform }.not_to have_enqueued_job(described_class)
      end

      it "sends the DM" do
        perform
        expect(Telegram::BotDmService).to have_received(:call).with(chat_id: 555_001, text: "Ждут загрузки")
      end
    end

    context "with the last attempt after another device was reached" do
      let(:options) { { device_ids: [ phone.id ], attempt: 3, reached: true } }

      it "sends no DM" do
        perform
        expect(Telegram::BotDmService).not_to have_received(:call)
      end
    end
  end

  shared_examples "a skipped notification" do
    before { perform }

    it "pushes nothing" do
      expect(pushed).to be_empty
    end

    it "sends no DM" do
      expect(Telegram::BotDmService).not_to have_received(:call)
    end
  end

  context "when the music_sync toggle is off" do
    before { toggle.update!(enabled: false) }

    it_behaves_like "a skipped notification"
  end

  context "when the user lost the judge grant" do
    before { user.user_grants.destroy_all }

    it_behaves_like "a skipped notification"
  end

  context "when the user was deleted after the job was enqueued" do
    let(:doomed) { create(:user) }

    before do
      described_class.perform_later(doomed, message)
      doomed.destroy!
    end

    it "drops the job" do
      expect { perform_enqueued_jobs }.not_to raise_error
    end
  end
end
