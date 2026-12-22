# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
#
# OAUTH_CALLBACK_PARAMETERS matches the exact names only, so `role_code` and the like stay readable. It masks request
# parameters, not model attributes: `code` and `state` are ordinary columns (roles, grants, music sources).
OAUTH_CALLBACK_PARAMETERS = /\A(code|state)\z/

Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc, :authorization,
  OAUTH_CALLBACK_PARAMETERS
]

ActiveSupport.on_load(:active_record) do
  self.filter_attributes -= [ OAUTH_CALLBACK_PARAMETERS ]
end
