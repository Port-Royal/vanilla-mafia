# A let_it_be record is one Ruby object shared by every example in its group. The transaction rolls back
# the database after each example, but not that object: an attribute an example assigns, an association it
# loads or changes, a `reload` that picks up a change made inside the example all stay on it, and later
# examples see them. Reloading the record at the start of each example (one SELECT per record used) gives
# every example the database state the group set up. Arrays of records are reloaded element by element.
TestProf::LetItBe.configure do |config|
  config.default_modifiers[:reload] = true
end
