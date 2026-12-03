# Devise's sign_in hands the record itself to Warden, so the next request's current_user is that very object.
# For a let_it_be user, that object is shared by every example in the group: whatever a controller (or the
# example itself) changes on it stays in memory after the transaction rolls back, and later examples sign in
# a stale user. Here the next request loads the user from the database, as a real session does. A record that is
# not in the database (unsaved, or deleted before the request) is signed in as is, as Devise would.
module FreshSignIn
  def sign_in(resource, scope: nil)
    scope ||= Devise::Mapping.find_scope!(resource)
    Warden.on_next_request do |proxy|
      proxy.set_user(resource.class.find_by(id: resource.id) || resource, event: :authentication, scope:)
    end
  end
end

RSpec.configure do |config|
  config.prepend FreshSignIn, type: :request
  config.prepend FreshSignIn, type: :system
end
