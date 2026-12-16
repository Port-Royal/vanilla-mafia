require "rails_helper"

RSpec.describe BroadcastPreferences, type: :controller do
  include Devise::Test::ControllerHelpers

  controller(ApplicationController) do
    include BroadcastPreferences

    def index
      render plain: [ I18n.locale, Current.datetime_format, Current.time_zone, Time.zone.name ].join(",")
    end
  end

  let_it_be(:user) { create(:user, locale: "en", datetime_format: "us_12h") }

  context "when a signed-in user with preferences of their own asks" do
    before do
      sign_in user
      cookies[:tz] = "Pacific/Kiritimati"
      cookies[:locale] = "en"
      cookies[:datetime_format] = "iso"
      get :index
    end

    it "uses the site's language, date format and time zone" do
      expect(response.body).to eq("ru,european_24h,UTC,UTC")
    end
  end

  # A thread serves one request after another, and I18n keeps the locale of the last one.
  context "when the thread served another language before" do
    before do
      I18n.locale = :en
      get :index
    end

    it { expect(response.body).to start_with("ru,") }
  end
end
