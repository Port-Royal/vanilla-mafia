require "rails_helper"

RSpec.describe ProcessTelegramWebhookJob do
  let_it_be(:user) { create(:user) }
  let_it_be(:telegram_author) { create(:telegram_author, telegram_user_id: 12345, user: user) }

  let(:long_text) { "A" * 500 }

  let(:payload) do
    {
      "update_id" => 1,
      "message" => {
        "text" => long_text,
        "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
        "chat" => { "id" => -100123 },
        "date" => 1710000000
      }
    }
  end

  describe "#perform" do
    context "when sender is whitelisted and message is long enough" do
      it "creates a draft news article" do
        expect { described_class.new.perform(payload) }.to change(News, :count).by(1)
      end

      it "sets the news title from the message text" do
        described_class.new.perform(payload)
        expect(News.last.title).to eq(long_text.truncate(255))
      end

      it "sets the news content as formatted HTML" do
        described_class.new.perform(payload)
        expect(News.last.content.body.to_plain_text).to eq(long_text)
      end

      it "sets the author to the linked user" do
        described_class.new.perform(payload)
        expect(News.last.author).to eq(user)
      end

      it "creates the news as a draft" do
        described_class.new.perform(payload)
        expect(News.last.status).to eq("draft")
      end

      it "records no message key when the message has no message_id" do
        described_class.new.perform(payload)
        expect(News.last.telegram_message_keys).to eq([])
      end

      it "does not call DownloadFileService" do
        allow(Telegram::DownloadFileService).to receive(:call)
        described_class.new.perform(payload)
        expect(Telegram::DownloadFileService).not_to have_received(:call)
      end
    end

    context "when message has a photo" do
      let(:payload) do
        {
          "update_id" => 1,
          "message" => {
            "photo" => [
              { "file_id" => "small_id", "file_size" => 1024, "width" => 90, "height" => 90 },
              { "file_id" => "large_id", "file_size" => 51200, "width" => 800, "height" => 800 }
            ],
            "caption" => long_text,
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100123 },
            "date" => 1710000000
          }
        }
      end

      let(:download_result) do
        Telegram::DownloadFileService::SuccessResult.new(
          io: StringIO.new("fake image"),
          filename: "photo.jpg",
          content_type: "image/jpeg"
        )
      end

      before do
        allow(Telegram::DownloadFileService).to receive(:call).and_return(download_result)
      end

      it "creates a news article" do
        expect { described_class.new.perform(payload) }.to change(News, :count).by(1)
      end

      it "downloads the largest photo" do
        described_class.new.perform(payload)
        expect(Telegram::DownloadFileService).to have_received(:call).with("large_id")
      end

      it "attaches the photo to the news article" do
        described_class.new.perform(payload)
        expect(News.last.photos).to be_attached
      end

      it "attaches the photo with correct filename" do
        described_class.new.perform(payload)
        expect(News.last.photos.first.filename.to_s).to eq("photo.jpg")
      end

      it "attaches the photo with correct content type" do
        described_class.new.perform(payload)
        expect(News.last.photos.first.content_type).to eq("image/jpeg")
      end

      context "when the file name carries no extension" do
        let(:download_result) do
          Telegram::DownloadFileService::SuccessResult.new(io: StringIO.new("fake image"), filename: "photo", content_type: "image/png")
        end

        it "keeps the content type Telegram reported" do
          described_class.new.perform(payload)
          expect(News.last.photos.first.content_type).to eq("image/png")
        end
      end
    end

    context "when photo download fails" do
      let(:payload) do
        {
          "update_id" => 1,
          "message" => {
            "photo" => [
              { "file_id" => "bad_id", "file_size" => 1024, "width" => 90, "height" => 90 }
            ],
            "caption" => long_text,
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100123 },
            "date" => 1710000000
          }
        }
      end

      let(:failure_result) do
        Telegram::DownloadFileService::FailureResult.new(description: "Download failed")
      end

      before do
        allow(Telegram::DownloadFileService).to receive(:call).and_return(failure_result)
      end

      it "still creates the news article" do
        expect { described_class.new.perform(payload) }.to change(News, :count).by(1)
      end

      it "does not attach any photo" do
        described_class.new.perform(payload)
        expect(News.last.photos).not_to be_attached
      end
    end

    context "when sender is not whitelisted" do
      let(:payload) do
        {
          "update_id" => 2,
          "message" => {
            "text" => long_text,
            "from" => { "id" => 99999, "username" => "stranger", "first_name" => "Bob" },
            "chat" => { "id" => -100123 }
          }
        }
      end

      it "does not create a news article" do
        expect { described_class.new.perform(payload) }.not_to change(News, :count)
      end
    end

    context "when message is shorter than 500 characters" do
      let(:payload) do
        {
          "update_id" => 3,
          "message" => {
            "text" => "A" * 499,
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100123 }
          }
        }
      end

      it "does not create a news article" do
        expect { described_class.new.perform(payload) }.not_to change(News, :count)
      end
    end

    context "when message is exactly 500 characters" do
      let(:payload) do
        {
          "update_id" => 3,
          "message" => {
            "text" => "A" * 500,
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100123 },
            "date" => 1710000000
          }
        }
      end

      it "creates a news article" do
        expect { described_class.new.perform(payload) }.to change(News, :count).by(1)
      end
    end

    context "when message is >= 500 raw characters but shorter after squish" do
      let(:text_with_newlines) { ("A" * 50 + "\n" * 10) * 9 }

      let(:payload) do
        {
          "update_id" => 3,
          "message" => {
            "text" => text_with_newlines,
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100123 },
            "date" => 1710000000
          }
        }
      end

      it "uses raw text length and creates a news article" do
        expect(text_with_newlines.strip.length).to be >= 500
        expect(text_with_newlines.squish.length).to be < 500
        expect { described_class.new.perform(payload) }.to change(News, :count).by(1)
      end
    end

    context "when message is nil (no message or edited_message key)" do
      let(:payload) { { "update_id" => 4 } }

      it "does not create a news article" do
        expect { described_class.new.perform(payload) }.not_to change(News, :count)
      end
    end

    context "when telegram author has no linked user and no player" do
      let_it_be(:unlinked_author) { create(:telegram_author, telegram_user_id: 55555, user: nil, player: nil) }

      let(:payload) do
        {
          "update_id" => 5,
          "message" => {
            "text" => long_text,
            "from" => { "id" => 55555, "username" => "orphan", "first_name" => "Nobody" },
            "chat" => { "id" => -100123 }
          }
        }
      end

      it "does not create a news article" do
        expect { described_class.new.perform(payload) }.not_to change(News, :count)
      end

      it "logs the silent drop as structured JSON at warn level" do
        logged = nil
        allow(Rails.logger).to receive(:warn) { |msg| logged = msg }
        described_class.new.perform(payload)
        expect(JSON.parse(logged)).to eq(
          "event" => "telegram_webhook.no_linked_user",
          "from_id" => 55555,
          "telegram_author_id" => unlinked_author.id
        )
      end
    end

    context "when telegram author has a linked player but no user (stub path)" do
      let_it_be(:player) { create(:player) }
      let_it_be(:telegram_author_with_player) do
        create(:telegram_author, telegram_user_id: 77777, user: nil, player: player)
      end

      let(:payload) do
        {
          "update_id" => 9,
          "message" => {
            "text" => long_text,
            "from" => { "id" => 77777, "username" => "tg_only", "first_name" => "Player" },
            "chat" => { "id" => -100123 },
            "date" => 1710000000
          }
        }
      end

      it "creates a news article" do
        expect { described_class.new.perform(payload) }.to change(News, :count).by(1)
      end

      it "authors the news with a stub user linked to the player" do
        described_class.new.perform(payload)
        expect(News.last.author.player).to eq(player)
      end

      it "marks the author as a telegram stub" do
        described_class.new.perform(payload)
        expect(News.last.author).to be_telegram_stub
      end

      it "caches the stub user on the telegram author" do
        described_class.new.perform(payload)
        expect(telegram_author_with_player.reload.user).to eq(News.last.author)
      end
    end

    context "when message text is blank" do
      let(:payload) do
        {
          "update_id" => 7,
          "message" => {
            "text" => "",
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100123 }
          }
        }
      end

      it "does not create a news article" do
        expect { described_class.new.perform(payload) }.not_to change(News, :count)
      end
    end

    context "when message text is only whitespace" do
      let(:payload) do
        {
          "update_id" => 8,
          "message" => {
            "text" => " " * 600,
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100123 }
          }
        }
      end

      it "does not create a news article" do
        expect { described_class.new.perform(payload) }.not_to change(News, :count)
      end
    end

    context "when message has formatting entities" do
      let(:bold_text) { "Bold " + "x" * 495 }

      let(:payload) do
        {
          "update_id" => 10,
          "message" => {
            "text" => bold_text,
            "entities" => [
              { "type" => "bold", "offset" => 0, "length" => 4 }
            ],
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100123 },
            "date" => 1710000000
          }
        }
      end

      it "stores formatted HTML in content" do
        described_class.new.perform(payload)
        expect(News.last.content.body.to_s).to include("<strong>Bold</strong>")
      end

      it "uses plain text for the title" do
        described_class.new.perform(payload)
        expect(News.last.title).to eq(bold_text.truncate(255))
      end
    end

    context "when message title would be too long" do
      let(:payload) do
        {
          "update_id" => 6,
          "message" => {
            "text" => "A" * 600,
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100123 },
            "date" => 1710000000
          }
        }
      end

      it "truncates the title to 255 characters" do
        described_class.new.perform(payload)
        expect(News.last.title.length).to be <= 255
      end
    end

    context "when it creates a draft" do
      it "notifies editors" do
        allow(NotifyEditorsAboutDraftService).to receive(:call)
        described_class.new.perform(payload)
        expect(NotifyEditorsAboutDraftService).to have_received(:call).with(News.last)
      end

      it "runs the player autolink service on the created news" do
        allow(AutolinkPlayersInNewsService).to receive(:call)
        described_class.new.perform(payload)
        expect(AutolinkPlayersInNewsService).to have_received(:call).with(News.last)
      end
    end

    context "when news score is below threshold" do
      before do
        allow(Telegram::NewsScorer).to receive(:call).and_return(0)
        FeatureToggle.find_or_create_by!(key: "news_score_threshold") do |ft|
          ft.enabled = true
          ft.value = "10"
          ft.description = "Minimum news score"
        end
      end

      it "does not create a news article" do
        expect { described_class.new.perform(payload) }.not_to change(News, :count)
      end

      it "logs the rejection as structured JSON at debug level" do
        allow(Rails.logger).to receive(:debug)
        described_class.new.perform(payload)
        expect(Rails.logger).to have_received(:debug).with(
          a_string_matching(/"event":"telegram_webhook\.rejected".*"score":0.*"threshold":10.*"from_id":12345[,}]/)
        )
      end
    end

    context "when news score meets threshold" do
      before do
        allow(Telegram::NewsScorer).to receive(:call).and_return(10)
        FeatureToggle.find_or_create_by!(key: "news_score_threshold") do |ft|
          ft.enabled = true
          ft.value = "10"
          ft.description = "Minimum news score"
        end
      end

      it "creates a news article" do
        expect { described_class.new.perform(payload) }.to change(News, :count).by(1)
      end

      it "passes the parsed result to the scorer" do
        described_class.new.perform(payload)
        expect(Telegram::NewsScorer).to have_received(:call).with(an_instance_of(Telegram::MessageParser::Result))
      end

      it "logs the acceptance as structured JSON at info level" do
        allow(Rails.logger).to receive(:info)
        described_class.new.perform(payload)
        expect(Rails.logger).to have_received(:info).with(
          a_string_matching(/"event":"telegram_webhook\.accepted".*"score":10.*"threshold":10.*"from_id":12345[,}]/)
        )
      end
    end

    context "when news score threshold has a custom value" do
      before do
        allow(Telegram::NewsScorer).to receive(:call).and_return(7)
        FeatureToggle.find_or_create_by!(key: "news_score_threshold") do |ft|
          ft.enabled = true
          ft.value = "5"
          ft.description = "Minimum news score"
        end
      end

      it "creates a news article when score meets the custom threshold" do
        expect { described_class.new.perform(payload) }.to change(News, :count).by(1)
      end
    end

    context "when news score threshold toggle has blank value" do
      before do
        allow(Telegram::NewsScorer).to receive(:call).and_return(5)
        FeatureToggle.find_or_create_by!(key: "news_score_threshold") do |ft|
          ft.enabled = true
          ft.value = ""
          ft.description = "Minimum news score"
        end
      end

      it "uses the default threshold and does not create a news article" do
        expect { described_class.new.perform(payload) }.not_to change(News, :count)
      end
    end

    context "when news score threshold toggle is disabled" do
      before do
        allow(Telegram::NewsScorer).to receive(:call).and_return(0)
        FeatureToggle.find_or_create_by!(key: "news_score_threshold") do |ft|
          ft.enabled = false
          ft.value = "10"
          ft.description = "Minimum news score"
        end
      end

      it "skips scoring and creates a news article" do
        expect { described_class.new.perform(payload) }.to change(News, :count).by(1)
        expect(Telegram::NewsScorer).not_to have_received(:call)
      end
    end

    context "when a telegram message is delivered again with the thread window off" do
      let(:message) do
        {
          "message_id" => 7,
          "text" => long_text,
          "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
          "chat" => { "id" => -100 },
          "date" => 1710000000
        }
      end
      let(:payload) { { "update_id" => 50, "message" => message } }
      let(:redelivery) { { "update_id" => 51, "message" => message } }

      before { described_class.new.perform(payload) }

      it "does not create a second draft" do
        expect { described_class.new.perform(redelivery) }.not_to change(News, :count)
      end

      it "does not notify editors again" do
        allow(NotifyEditorsAboutDraftService).to receive(:call)
        described_class.new.perform(redelivery)
        expect(NotifyEditorsAboutDraftService).not_to have_received(:call)
      end

      it "does not re-run the autolink service" do
        allow(AutolinkPlayersInNewsService).to receive(:call)
        described_class.new.perform(redelivery)
        expect(AutolinkPlayersInNewsService).not_to have_received(:call)
      end

      it "leaves the draft body as it was" do
        described_class.new.perform(redelivery.deep_merge("message" => { "text" => "Z" * 600 }))
        expect(News.sole.content.body.to_plain_text).to eq(long_text)
      end

      context "when it comes from another chat with the same message_id" do
        let(:other_chat) { redelivery.deep_merge("message" => { "chat" => { "id" => -200 } }) }

        it "creates a separate draft" do
          expect { described_class.new.perform(other_chat) }.to change(News, :count).by(1)
        end
      end
    end

    context "when the job is retried" do
      let(:message) do
        {
          "message_id" => 8,
          "text" => long_text,
          "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
          "chat" => { "id" => -100 },
          "date" => 1710000000
        }
      end
      let(:payload) { { "update_id" => 60, "message" => message } }

      def perform_with_one_retry(error)
        expect { described_class.perform_now(payload) }.to raise_error(error)
        described_class.perform_now(payload)
      end

      context "when the editor notification failed after the draft was saved" do
        before do
          allow(NotifyEditorsAboutDraftService).to receive(:call).and_invoke(->(_) { raise "SMTP down" }, ->(_) { })
        end

        it "ends with a single draft" do
          expect { perform_with_one_retry("SMTP down") }.to change(News, :count).by(1)
        end

        it "notifies the editors about the draft on the retry" do
          perform_with_one_retry("SMTP down")
          expect(NotifyEditorsAboutDraftService).to have_received(:call).with(News.sole).twice
        end

        it "marks the draft as notified" do
          perform_with_one_retry("SMTP down")
          expect(News.sole.editors_notification_pending).to be(false)
        end

        it "does not notify again on a later re-delivery" do
          perform_with_one_retry("SMTP down")
          described_class.perform_now(payload)
          expect(NotifyEditorsAboutDraftService).to have_received(:call).twice
        end
      end

      context "when the photo step failed after the draft was saved" do
        let(:message) do
          {
            "message_id" => 11,
            "caption" => long_text,
            "photo" => [ { "file_id" => "big", "file_size" => 100, "width" => 10, "height" => 10 } ],
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100 },
            "date" => 1710000000
          }
        end
        let(:unreadable_io) { Class.new(StringIO) { def read(*) = raise(IOError, "disk full") }.new("x") }

        before do
          allow(NotifyEditorsAboutDraftService).to receive(:call)
          allow(Telegram::DownloadFileService).to receive(:call).and_return(
            Telegram::DownloadFileService::SuccessResult.new(io: unreadable_io, filename: "p.jpg", content_type: "image/jpeg"),
            Telegram::DownloadFileService::SuccessResult.new(io: StringIO.new("img"), filename: "p.jpg", content_type: "image/jpeg")
          )
        end

        it "rolls the draft back when the attempt fails" do
          expect { described_class.perform_now(payload) }.to raise_error(IOError)
          expect(News.count).to eq(0)
        end

        it "ends with a single draft" do
          expect { perform_with_one_retry(IOError) }.to change(News, :count).by(1)
        end

        it "attaches the photo on the retry" do
          perform_with_one_retry(IOError)
          expect(News.sole.photos.count).to eq(1)
        end

        it "notifies the editors once, about the complete draft" do
          perform_with_one_retry(IOError)
          expect(NotifyEditorsAboutDraftService).to have_received(:call).with(News.sole).once
        end
      end
    end

    context "when an imported message is edited with the thread window off" do
      let(:message) do
        {
          "message_id" => 9,
          "text" => long_text,
          "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
          "chat" => { "id" => -100 },
          "date" => 1710000000
        }
      end
      let(:edited_text) { "Fixed " + "B" * 600 }
      let(:edit) do
        {
          "update_id" => 71,
          "edited_message" => message.merge(
            "text" => edited_text,
            "entities" => [ { "type" => "bold", "offset" => 0, "length" => 5 } ]
          )
        }
      end

      # Nested contexts override this to stub Telegram before the original import.
      def stub_telegram_downloads; end

      before do
        stub_telegram_downloads
        described_class.new.perform({ "update_id" => 70, "message" => message })
      end

      let(:draft) { News.sole }

      it "does not create a second draft" do
        expect { described_class.new.perform(edit) }.not_to change(News, :count)
      end

      it "replaces the draft body with the edited text" do
        described_class.new.perform(edit)
        expect(draft.content.body.to_s).to include("<strong>Fixed</strong>")
        expect(draft.content.body.to_plain_text).not_to include(long_text)
      end

      it "retitles the draft from the edited text" do
        described_class.new.perform(edit)
        expect(draft.title).to eq(edited_text.truncate(255))
      end

      it "does not notify editors again" do
        allow(NotifyEditorsAboutDraftService).to receive(:call)
        described_class.new.perform(edit)
        expect(NotifyEditorsAboutDraftService).not_to have_received(:call)
      end

      it "re-runs the autolink service on the updated draft" do
        allow(AutolinkPlayersInNewsService).to receive(:call)
        described_class.new.perform(edit)
        expect(AutolinkPlayersInNewsService).to have_received(:call).with(draft)
      end

      it "records a fixed-size digest of the imported draft, not its text" do
        expect(draft.telegram_import_digest).to match(/\A\h{64}\z/)
      end

      it "rolls the edit back when a later step fails" do
        allow(AutolinkPlayersInNewsService).to receive(:call).and_raise("autolink down")
        expect { described_class.new.perform(edit) }.to raise_error("autolink down")
        expect(draft.content.body.to_plain_text).to eq(long_text)
      end

      it "keeps the edited message key on the draft" do
        described_class.new.perform(edit)
        expect(draft.telegram_message_keys).to eq([ "-100:9" ])
      end

      context "when the edit is shorter than the import minimum" do
        let(:edited_text) { "short fix" }

        it "still updates the existing draft" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to eq("short fix")
        end
      end

      context "when the edit removes all text" do
        let(:edit) { { "update_id" => 72, "edited_message" => message.merge("text" => " ") } }

        it "leaves the draft as it was" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to eq(long_text)
        end
      end

      context "when the draft has been published" do
        before { News.sole.publish! }

        it "leaves the published news as it was" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to eq(long_text)
        end

        it "does not create a new draft" do
          expect { described_class.new.perform(edit) }.not_to change(News, :count)
        end
      end

      context "when the draft was published and then unpublished" do
        before do
          News.sole.publish!
          News.sole.unpublish!
        end

        it "leaves the draft as it was" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to eq(long_text)
        end
      end

      context "when the news is marked published without a publish date" do
        before { News.sole.update!(status: :published) }

        it "leaves the news as it was" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to eq(long_text)
        end
      end

      context "when another message was folded into the draft" do
        before { News.sole.update_column(:telegram_message_keys, [ "-100:9", "-100:10" ]) }

        it "leaves the draft as it was" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to eq(long_text)
        end
      end

      context "when an editor has changed the body" do
        before { News.sole.update!(content: "<p>Editor version</p>") }

        it "keeps the editor's body" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to eq("Editor version")
        end

        it "keeps the title" do
          described_class.new.perform(edit)
          expect(draft.title).to eq(long_text.truncate(255))
        end
      end

      context "when an editor has changed only the title" do
        before { News.sole.update!(title: "Editor title") }

        it "keeps the editor's title" do
          described_class.new.perform(edit)
          expect(draft.title).to eq("Editor title")
        end

        it "keeps the body" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to eq(long_text)
        end
      end

      context "when the draft was imported before import digests existed" do
        before { News.sole.update_column(:telegram_import_digest, nil) }

        it "leaves the draft as it was" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to eq(long_text)
        end
      end

      context "when the message is edited twice" do
        let(:second_edit) { { "update_id" => 74, "edited_message" => message.merge("text" => "Second " + "C" * 600) } }

        it "applies the second edit too" do
          described_class.new.perform(edit)
          described_class.new.perform(second_edit)
          expect(draft.content.body.to_plain_text).to start_with("Second")
        end
      end

      context "when the player autolink rewrote the imported body" do
        let_it_be(:player) { create(:player, name: "Кузнецов") }
        let(:message) do
          {
            "message_id" => 9,
            "text" => "Кузнецов " + long_text,
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100 },
            "date" => 1710000000
          }
        end

        # let_it_be runs before every before hook, so the toggle is on for the import in the outer one.
        let_it_be(:autolink_toggle) do
          FeatureToggle.create!(key: "news_autolink_players", enabled: true, value: "", description: "autolink")
        end

        it "links the player in the imported body" do
          expect(draft.content.body.to_html).to include("<a ")
        end

        it "still applies the edit" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to start_with("Fixed")
        end

        it "drops the mention of the player the edit no longer names" do
          expect { described_class.new.perform(edit) }
            .to change { draft.reload.mentioned_players.to_a }.from([ player ]).to([])
        end
      end

      context "when a later duplicate draft has the same key" do
        let!(:duplicate) do
          News.create!(title: "dup", content: "<p>dup</p>", author: user, status: :draft,
                       telegram_message_keys: [ "-100:9" ])
        end
        let(:draft) { News.where.not(id: duplicate.id).sole }

        it "updates the original draft" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to start_with("Fixed")
        end

        it "leaves the later duplicate as it was" do
          described_class.new.perform(edit)
          expect(duplicate.reload.content.body.to_plain_text).to eq("dup")
        end
      end

      context "when the imported message had a photo" do
        let(:message) do
          {
            "message_id" => 9,
            "caption" => long_text,
            "photo" => [ { "file_id" => "old_photo", "file_size" => 100, "width" => 10, "height" => 10 } ],
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100 },
            "date" => 1710000000
          }
        end
        let(:edit) { { "update_id" => 76, "edited_message" => message.merge("caption" => edited_text) } }

        def stub_telegram_downloads
          allow(Telegram::DownloadFileService).to receive(:call) do
            Telegram::DownloadFileService::SuccessResult.new(io: StringIO.new("img"), filename: "old.jpg", content_type: "image/jpeg")
          end
        end

        it "rewrites the body from the edited caption" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to start_with("Fixed")
        end

        it "keeps the photo in the gallery" do
          described_class.new.perform(edit)
          expect(draft.photos.map { |photo| photo.filename.to_s }).to eq([ "old.jpg" ])
        end

        context "when the edit replaces the photo" do
          let(:edit) do
            {
              "update_id" => 77,
              "edited_message" => message.merge(
                "caption" => edited_text,
                "photo" => [ { "file_id" => "new_photo", "file_size" => 100, "width" => 10, "height" => 10 } ]
              )
            }
          end

          it "keeps the old photo and does not download the new one" do
            described_class.new.perform(edit)
            expect(draft.photos.count).to eq(1)
            expect(Telegram::DownloadFileService).not_to have_received(:call).with("new_photo")
          end
        end
      end

      context "when the same update is delivered as a plain message again" do
        let(:edit) { { "update_id" => 73, "message" => message.merge("text" => edited_text) } }

        it "leaves the draft as it was" do
          described_class.new.perform(edit)
          expect(draft.content.body.to_plain_text).to eq(long_text)
        end
      end
    end

    context "when an edited message was never imported" do
      let(:edit) do
        {
          "update_id" => 80,
          "edited_message" => {
            "message_id" => 10,
            "text" => long_text,
            "from" => { "id" => 12345, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => -100 },
            "date" => 1710000000
          }
        }
      end

      it "imports it as a new draft" do
        expect { described_class.new.perform(edit) }.to change(News, :count).by(1)
      end
    end

    context "with thread-window feature toggle enabled" do
      def enable_thread_window(strategy: "sliding", seconds: 900)
        upsert_toggle("telegram_thread_window", enabled: true, value: "")
        upsert_toggle("telegram_thread_window_seconds", enabled: true, value: seconds.to_s)
        upsert_toggle("telegram_thread_window_strategy", enabled: true, value: strategy)
      end

      def upsert_toggle(key, enabled:, value:)
        toggle = FeatureToggle.find_or_initialize_by(key: key)
        toggle.assign_attributes(enabled: enabled, value: value, description: key)
        toggle.save!
      end

      def payload_with(text: long_text, from_id: 12345, update_id: 100, photo: nil, message_id: nil, chat_id: -1, edited: false)
        msg = { "from" => { "id" => from_id, "username" => "x", "first_name" => "X" }, "chat" => { "id" => chat_id }, "date" => 1710000000 }
        msg["text"] = text if text
        msg["photo"] = photo if photo
        msg["message_id"] = message_id if message_id
        { "update_id" => update_id, (edited ? "edited_message" : "message") => msg }
      end

      before { enable_thread_window }

      context "when no open thread exists" do
        it "creates a new draft and marks thread timestamps" do
          freeze_time do
            described_class.new.perform(payload_with(update_id: 200))
            news = News.last
            expect(news.telegram_thread_started_at).to eq(Time.current)
            expect(news.telegram_thread_last_message_at).to eq(Time.current)
          end
        end

        it "still enforces the MIN_TEXT_LENGTH gate for the opener" do
          expect {
            described_class.new.perform(payload_with(text: "short", update_id: 201))
          }.not_to change(News, :count)
        end

        it "records the telegram message key on the new draft" do
          described_class.new.perform(payload_with(update_id: 210, message_id: 555))
          expect(News.last.telegram_message_keys).to eq([ "-1:555" ])
        end
      end

      context "when an open thread exists for the same author" do
        let_it_be(:second_text) { "B" * 50 }

        let!(:thread_draft) do
          news = News.create!(
            title: "first",
            content: "<p>First message body</p>",
            author: user,
            status: :draft,
            telegram_thread_started_at: 2.minutes.ago,
            telegram_thread_last_message_at: 2.minutes.ago
          )
          news
        end

        it "appends the new text to the existing draft instead of creating one" do
          expect {
            described_class.new.perform(payload_with(text: second_text, update_id: 300))
          }.not_to change(News, :count)
          expect(thread_draft.reload.content.body.to_html).to include("First message body").and include(second_text)
        end

        it "updates telegram_thread_last_message_at to now" do
          freeze_time do
            described_class.new.perform(payload_with(text: second_text, update_id: 301))
            expect(thread_draft.reload.telegram_thread_last_message_at).to eq(Time.current)
          end
        end

        it "appends short text that would otherwise be rejected by MIN_TEXT_LENGTH" do
          described_class.new.perform(payload_with(text: "tiny", update_id: 302))
          expect(thread_draft.reload.content.body.to_plain_text).to include("tiny")
        end

        it "does not record a key when the message has no message_id" do
          described_class.new.perform(payload_with(text: "tiny", update_id: 306))
          expect(thread_draft.reload.telegram_message_keys).to eq([])
        end

        it "records the composite key when the appended message has a message_id" do
          described_class.new.perform(payload_with(text: "tiny", update_id: 307, message_id: 4242))
          expect(thread_draft.reload.telegram_message_keys).to eq([ "-1:4242" ])
        end

        it "re-runs the player autolink service on the updated draft" do
          allow(AutolinkPlayersInNewsService).to receive(:call)
          described_class.new.perform(payload_with(text: "tiny", update_id: 304))
          expect(AutolinkPlayersInNewsService).to have_received(:call).with(thread_draft)
        end

        it "does not re-notify editors about the existing draft" do
          allow(NotifyEditorsAboutDraftService).to receive(:call)
          described_class.new.perform(payload_with(text: "tiny", update_id: 305))
          expect(NotifyEditorsAboutDraftService).not_to have_received(:call)
        end

        it "embeds inline photos in body and does not attach to gallery" do
          download_result = Telegram::DownloadFileService::SuccessResult.new(
            io: StringIO.new("fake image"),
            filename: "p.jpg",
            content_type: "image/jpeg"
          )
          allow(Telegram::DownloadFileService).to receive(:call).and_return(download_result)

          described_class.new.perform(payload_with(
            text: nil,
            update_id: 303,
            photo: [ { "file_id" => "big", "file_size" => 100, "width" => 10, "height" => 10 } ]
          ))

          thread_draft.reload
          expect(thread_draft.content.body.to_html).to include("action-text-attachment")
          expect(thread_draft.photos).not_to be_attached
          expect(Telegram::DownloadFileService).to have_received(:call).with("big")
        end
      end

      context "when the same telegram message is delivered more than once" do
        let!(:thread_draft) do
          News.create!(
            title: "first",
            content: "<p>First message body</p>",
            author: user,
            status: :draft,
            telegram_thread_started_at: 1.minute.ago,
            telegram_thread_last_message_at: 1.minute.ago,
            telegram_message_keys: [ "-1:777" ]
          )
        end

        it "does not append a re-delivery of an already-imported message" do
          described_class.new.perform(payload_with(text: "B" * 50, update_id: 900, message_id: 777))
          expect(thread_draft.reload.content.body.to_plain_text).to eq("First message body")
        end

        it "does not append when the duplicate arrives as an edited_message" do
          described_class.new.perform(payload_with(text: "C" * 50, update_id: 901, message_id: 777, edited: true))
          expect(thread_draft.reload.content.body.to_plain_text).to eq("First message body")
        end

        it "does not bump telegram_thread_last_message_at for a duplicate" do
          freeze_time do
            original = thread_draft.telegram_thread_last_message_at
            described_class.new.perform(payload_with(text: "D" * 50, update_id: 902, message_id: 777))
            expect(thread_draft.reload.telegram_thread_last_message_at).to eq(original)
          end
        end

        it "does not re-run the autolink service for a duplicate" do
          allow(AutolinkPlayersInNewsService).to receive(:call)
          described_class.new.perform(payload_with(text: "D" * 50, update_id: 903, message_id: 777))
          expect(AutolinkPlayersInNewsService).not_to have_received(:call)
        end

        it "appends and records a distinct, not-yet-imported message" do
          described_class.new.perform(payload_with(text: "E" * 50, update_id: 904, message_id: 888))
          thread_draft.reload
          expect(thread_draft.content.body.to_plain_text).to include("E" * 50)
          expect(thread_draft.telegram_message_keys).to contain_exactly("-1:777", "-1:888")
        end

        it "does not append a message already imported into another draft" do
          News.create!(title: "older", content: "<p>older</p>", author: user, status: :draft,
                       telegram_message_keys: [ "-1:999" ])
          described_class.new.perform(payload_with(text: "G" * 50, update_id: 906, message_id: 999))
          expect(thread_draft.reload.content.body.to_plain_text).to eq("First message body")
        end

        it "appends a message that reuses the numeric id from a different chat" do
          described_class.new.perform(payload_with(text: "F" * 50, update_id: 905, message_id: 777, chat_id: -2))
          thread_draft.reload
          expect(thread_draft.content.body.to_plain_text).to include("F" * 50)
          expect(thread_draft.telegram_message_keys).to contain_exactly("-1:777", "-2:777")
        end
      end

      context "when an imported message is edited" do
        let(:photo) { [ { "file_id" => "big", "file_size" => 100, "width" => 10, "height" => 10 } ] }

        before do
          allow(Telegram::DownloadFileService).to receive(:call) do
            Telegram::DownloadFileService::SuccessResult.new(io: StringIO.new("img"), filename: "p", content_type: "image/png")
          end
        end

        context "when the thread holds only the opener" do
          before { described_class.new.perform(payload_with(update_id: 1100, message_id: 41)) }

          it "rewrites the opener from the edit" do
            described_class.new.perform(payload_with(text: "Fixed " + "H" * 50, update_id: 1101, message_id: 41, edited: true))
            expect(News.sole.content.body.to_plain_text).to eq("Fixed " + "H" * 50)
          end
        end

        context "when the opener embedded a photo" do
          before { described_class.new.perform(payload_with(update_id: 1102, message_id: 42, photo: photo)) }

          it "embeds the photo after the opener's text" do
            body = News.sole.content.body
            expect(body.to_plain_text).to start_with(long_text)
            expect(body.attachments.size).to eq(1)
          end

          it "stores the embedded photo under Telegram's file name and type" do
            expect(ActiveStorage::Blob.last).to have_attributes(filename: ActiveStorage::Filename.new("p"), content_type: "image/png")
          end

          it "keeps the embedded photo next to the edited text" do
            described_class.new.perform(payload_with(text: "Fixed " + "I" * 50, update_id: 1103, message_id: 42, photo: photo, edited: true))
            body = News.sole.content.body
            expect(body.to_plain_text).to start_with("Fixed")
            expect(body.attachments.size).to eq(1)
          end
        end

        context "when the edited message is one of several in an open thread" do
          before do
            described_class.new.perform(payload_with(update_id: 1104, message_id: 43))
            described_class.new.perform(payload_with(text: "J" * 50, update_id: 1105, message_id: 44))
          end

          it "neither appends it again nor rewrites the thread" do
            described_class.new.perform(payload_with(text: "K" * 50, update_id: 1106, message_id: 44, edited: true))
            expect(News.sole.content.body.to_plain_text.delete("\n")).to eq(long_text + "J" * 50)
          end
        end
      end

      context "when the most recent thread is past the sliding window" do
        let!(:stale_draft) do
          News.create!(
            title: "old",
            content: "<p>old</p>",
            author: user,
            status: :draft,
            telegram_thread_started_at: 2.hours.ago,
            telegram_thread_last_message_at: 30.minutes.ago
          )
        end

        before { enable_thread_window(strategy: "sliding", seconds: 900) }

        it "creates a new draft and does not touch the stale one" do
          expect {
            described_class.new.perform(payload_with(update_id: 400))
          }.to change(News, :count).by(1)
          expect(stale_draft.reload.content.body.to_plain_text).to eq("old")
        end
      end

      context "with fixed-window strategy" do
        before { enable_thread_window(strategy: "fixed", seconds: 600) }

        context "when first message is within the fixed window" do
          let!(:thread_draft) do
            News.create!(
              title: "first",
              content: "<p>F</p>",
              author: user,
              status: :draft,
              telegram_thread_started_at: 5.minutes.ago,
              telegram_thread_last_message_at: 1.minute.ago
            )
          end

          it "appends to the thread" do
            expect {
              described_class.new.perform(payload_with(update_id: 500))
            }.not_to change(News, :count)
            expect(thread_draft.reload.content.body.to_html).to include("F")
          end
        end

        context "when first message is older than the fixed window" do
          let!(:thread_draft) do
            News.create!(
              title: "stale fixed",
              content: "<p>S</p>",
              author: user,
              status: :draft,
              telegram_thread_started_at: 20.minutes.ago,
              telegram_thread_last_message_at: 30.seconds.ago
            )
          end

          it "creates a new draft (fixed window does not extend with activity)" do
            expect {
              described_class.new.perform(payload_with(update_id: 501))
            }.to change(News, :count).by(1)
          end
        end
      end

      context "when threaded news belongs to a different author" do
        let_it_be(:other_user) { create(:user) }
        let!(:other_draft) do
          News.create!(
            title: "other",
            content: "<p>O</p>",
            author: other_user,
            status: :draft,
            telegram_thread_started_at: 1.minute.ago,
            telegram_thread_last_message_at: 1.minute.ago
          )
        end

        it "creates a new draft for the current author" do
          expect {
            described_class.new.perform(payload_with(update_id: 600))
          }.to change(News, :count).by(1)
          expect(News.last.author).to eq(user)
        end
      end

      context "when the only matching draft was already published" do
        let!(:published) do
          News.create!(
            title: "pub",
            content: "<p>P</p>",
            author: user,
            status: :published,
            published_at: Time.current,
            telegram_thread_started_at: 1.minute.ago,
            telegram_thread_last_message_at: 1.minute.ago
          )
        end

        it "creates a new draft and leaves the published article alone" do
          expect {
            described_class.new.perform(payload_with(update_id: 700))
          }.to change(News, :count).by(1)
          expect(published.reload.content.body.to_plain_text).to eq("P")
        end
      end
    end

    context "with a force-import DM" do
      let(:operator_id) { 12345 }
      let(:operator_chat_id) { 12345 }

      let(:dm_payload) do
        {
          "update_id" => 5000,
          "message" => {
            "text" => "https://t.me/c/1111111111/678",
            "from" => { "id" => operator_id, "username" => "reporter", "first_name" => "Alex" },
            "chat" => { "id" => operator_chat_id, "type" => "private" },
            "date" => 1_710_000_000
          }
        }
      end

      before do
        FeatureToggle.find_or_create_by!(key: "telegram_force_import_enabled") do |ft|
          ft.enabled = true
          ft.value = ""
          ft.description = "force_import"
        end
        allow(Telegram::ForceImportService).to receive(:call)
      end

      it "dispatches to ForceImportService" do
        described_class.new.perform(dm_payload)
        expect(Telegram::ForceImportService).to have_received(:call).with(
          parsed_link: an_instance_of(Telegram::MessageLinkParser::Result),
          operator_chat_id: operator_chat_id,
          operator_user: user
        )
      end

      it "does not run the normal news-draft pipeline" do
        expect { described_class.new.perform(dm_payload) }.not_to change(News, :count)
      end

      context "when DM text is not a recognized link" do
        let(:dm_payload) do
          {
            "update_id" => 5001,
            "message" => {
              "text" => "hello bot",
              "from" => { "id" => operator_id, "username" => "reporter", "first_name" => "Alex" },
              "chat" => { "id" => operator_chat_id, "type" => "private" },
              "date" => 1_710_000_000
            }
          }
        end

        before { allow(Telegram::BotDmService).to receive(:call).and_return(true) }

        it "DMs help text" do
          described_class.new.perform(dm_payload)
          expect(Telegram::BotDmService).to have_received(:call).with(
            chat_id: operator_chat_id, text: I18n.t("telegram.force_import.bad_link")
          )
        end

        it "does not dispatch to ForceImportService" do
          described_class.new.perform(dm_payload)
          expect(Telegram::ForceImportService).not_to have_received(:call)
        end
      end

      context "when the operator edits a link they already sent" do
        let(:edited_dm) { { "update_id" => 5003, "edited_message" => dm_payload["message"] } }

        context "when the edited DM is long enough to pass for news" do
          let(:edited_dm) do
            { "update_id" => 5004, "edited_message" => dm_payload["message"].merge("text" => long_text) }
          end

          it "neither imports it as news nor answers it" do
            allow(Telegram::BotDmService).to receive(:call)
            expect { described_class.new.perform(edited_dm) }.not_to change(News, :count)
            expect(Telegram::BotDmService).not_to have_received(:call)
          end
        end

        it "does not force-import again" do
          described_class.new.perform(edited_dm)
          expect(Telegram::ForceImportService).not_to have_received(:call)
        end

        it "does not create a draft" do
          expect { described_class.new.perform(edited_dm) }.not_to change(News, :count)
        end
      end

      context "when DM is from a non-whitelisted sender" do
        let(:dm_payload) do
          {
            "update_id" => 5002,
            "message" => {
              "text" => "https://t.me/c/1111111111/678",
              "from" => { "id" => 99999, "username" => "stranger", "first_name" => "Bob" },
              "chat" => { "id" => 99999, "type" => "private" },
              "date" => 1_710_000_000
            }
          }
        end

        it "does not dispatch to ForceImportService and does not create a draft" do
          expect { described_class.new.perform(dm_payload) }.not_to change(News, :count)
          expect(Telegram::ForceImportService).not_to have_received(:call)
        end
      end
    end

    context "with thread-window feature toggle disabled (default)" do
      it "creates a fresh draft on every qualifying message (no append)" do
        expect {
          2.times { |i|
            described_class.new.perform({
              "update_id" => 900 + i,
              "message" => {
                "text" => long_text,
                "from" => { "id" => 12345, "username" => "r", "first_name" => "A" },
                "chat" => { "id" => -1 },
                "date" => 1710000000
              }
            })
          }
        }.to change(News, :count).by(2)
      end
    end
  end

  describe "concurrency controls" do
    it "serializes jobs to one at a time per Telegram sender" do
      expect(described_class.concurrency_limit).to eq(1)
    end

    it "keys the concurrency lock on the sender's Telegram user id" do
      job = described_class.new(payload)
      expect(job.concurrency_key).to include("12345")
    end

    it "falls back to edited_message sender when message is absent" do
      edited_payload = {
        "update_id" => 2,
        "edited_message" => {
          "text" => long_text,
          "from" => { "id" => 99999, "username" => "reporter" },
          "chat" => { "id" => -100123 },
          "date" => 1710000000
        }
      }
      job = described_class.new(edited_payload)
      expect(job.concurrency_key).to include("99999")
    end
  end
end
