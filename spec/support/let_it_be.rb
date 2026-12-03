# A let_it_be record is one Ruby object shared by every example in its group. The transaction rolls back
# the database after each example, but not that object: an attribute an example assigns, an association it
# loads or changes, a `reload` that picks up a change made inside the example all stay on it, and later
# examples see them. So every let_it_be record is reloaded on its first use in each example (one SELECT per
# record used; arrays element by element), which resets its attributes, associations and dirty tracking.
#
# `reload` keeps the same object, so it does not reset what ActiveRecord#reload leaves alone: `destroyed?`
# after a `destroy!`, `errors` from an earlier `valid?`, memoized instance variables. For records an example
# destroys or that memoize state, declare `refind: true, reload: false` (a new object per example; without
# `reload: false` both modifiers run, as declaration options merge with this default). Reloading also turns
# anything that responds to `to_ary` into an Array, so a let_it_be relation is an Array inside examples.
TestProf::LetItBe.configure do |config|
  config.default_modifiers[:reload] = true
end
