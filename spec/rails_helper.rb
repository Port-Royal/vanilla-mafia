# NO_COVERAGE=1 skips SimpleCov — evilution loads this file in every forked mutation child.
unless ENV['NO_COVERAGE']
  require 'simplecov'
  SimpleCov.start 'rails' do
    minimum_coverage 85 unless ENV['DISABLE_COVERAGE_GATE']
  end
end

require 'spec_helper'
ENV['RAILS_ENV'] ||= 'test'
require_relative '../config/environment'
abort("The Rails environment is running in production mode!") if Rails.env.production?
require 'rspec/rails'
require 'shoulda-matchers'
require 'test_prof/recipes/rspec/let_it_be'

Rails.root.glob('spec/support/**/*.rb').sort_by(&:to_s).each { |f| require f }

begin
  ActiveRecord::Migration.maintain_test_schema!
rescue ActiveRecord::PendingMigrationError => e
  abort e.to_s.strip
end

RSpec.configure do |config|
  config.use_transactional_fixtures = true
  # Absolute, so fixtures resolve from mutation children that run outside Rails.root.
  config.file_fixture_path = Rails.root.join("spec/fixtures/files").to_s
  config.infer_spec_type_from_file_location!
  config.filter_rails_from_backtrace!

  config.include FactoryBot::Syntax::Methods
  config.include ActiveSupport::Testing::TimeHelpers
  config.include Devise::Test::IntegrationHelpers, type: :request
  config.include Devise::Test::IntegrationHelpers, type: :system

  config.around do |example|
    I18n.with_locale(I18n.default_locale) { example.run }
  end

  config.before { Rails.cache.clear }
end

Shoulda::Matchers.configure do |config|
  config.integrate do |with|
    with.test_framework :rspec
    with.library :rails
  end
end
