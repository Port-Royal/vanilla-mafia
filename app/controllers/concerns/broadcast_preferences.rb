# What a broadcast scene shows must not depend on who opens it. The scene's poll of state.json comes from a sandbox,
# without cookies, so a version or a club.js built in the language or time zone of a signed-in admin would never match
# what the poll gets, and the scene would reload forever. Every broadcast address therefore uses the site's defaults.
# They are set, not just left alone, because a thread keeps the locale of the request it served before.
module BroadcastPreferences
  private

  def set_preferences
    I18n.locale = I18n.default_locale
    Current.datetime_format = SetPreferences::DEFAULT_DATETIME_FORMAT
    Current.time_zone = SetPreferences::DEFAULT_TIME_ZONE
  end
end
