module Avo
  # Avo's own Avo::BaseResource is an empty class meant to be replaced by the app's, which this file is.
  class BaseResource < Avo::Resources::Base
    # Avo destroys with destroy! and adds the exception's message ("Failed to destroy Competition with id=1") to the
    # record's errors, which it then shows in the delete alert after the reason a dependent: :restrict_with_error left.
    # A plain destroy returns false instead of raising, so the alert shows only the reason, or Avo's own "failed"
    # message when the record gave none. A destroy that still raises (dependent: :restrict_with_exception, a foreign
    # key) goes through Avo's perform_action_and_record_errors rescue as before, which shows the exception's message.
    def destroy_record(record)
      record.destroy
    end
  end
end
