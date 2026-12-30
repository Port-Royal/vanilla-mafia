# Request specs check eager loading by counting the SQL a request runs.
module SqlQueries
  IGNORED_NAMES = %w[SCHEMA TRANSACTION].freeze

  # The SQL the block runs, leaving out schema, transaction and cached queries.
  # The cache starts empty, as it does for a real request: an example runs in one executor, so it would otherwise keep
  # the queries of an earlier request and leave them out of the count.
  def queries_during(&)
    ActiveRecord::Base.clear_query_caches_for_current_thread
    queries = []
    recorder = ->(*, payload) { queries << payload[:sql] unless payload[:name].in?(IGNORED_NAMES) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(recorder, "sql.active_record", &)
    queries
  end
end

RSpec.configure do |config|
  config.include SqlQueries, type: :request
end
