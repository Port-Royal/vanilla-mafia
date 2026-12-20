# Avo keeps the request's user, params and view context in Avo::Current, a CurrentAttributes class. rspec-rails resets
# CurrentAttributes only for the spec types it infers, and specs under spec/avo get none, so a value an example sets
# would leak into the next one. Reset it after every example, whatever its type.
RSpec.configure do |config|
  config.after { Avo::Current.reset }
end
