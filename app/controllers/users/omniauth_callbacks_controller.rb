class Users::OmniauthCallbacksController < Devise::OmniauthCallbacksController
  def google_oauth2
    unless auth
      redirect_to new_user_session_path, alert: I18n.t("devise.omniauth_callbacks.failure", kind: "Google", reason: "invalid")
      return
    end

    user = find_or_create_user

    if user
      sign_in_and_redirect user, event: :authentication
      set_flash_message(:notice, :success, kind: "Google") if is_navigational_format?
    else
      redirect_to new_user_session_path, alert: I18n.t("devise.omniauth_callbacks.failure", kind: "Google", reason: "invalid")
    end
  end

  def failure
    redirect_to new_user_session_path, alert: I18n.t("devise.omniauth_callbacks.failure", kind: "Google", reason: failure_message)
  end

  private

  def auth
    request.env["omniauth.auth"]
  end

  # Fails closed: linking by email trusts this claim, so a missing claim or raw_info, or a string "false", counts as
  # unverified. omniauth-google-oauth2 copies it from the OIDC userinfo response, where it is a JSON boolean.
  def email_verified?
    ActiveModel::Type::Boolean.new.cast(auth.dig(:extra, :raw_info, :email_verified)) == true
  end

  def normalized_email
    auth.info.email.to_s.strip.downcase
  end

  def find_or_create_user
    user = User.find_by(provider: auth.provider, uid: auth.uid)
    return user if user

    return unless email_verified?

    email = normalized_email
    return if email.blank?

    user = User.find_by(email: email)
    return create_user(email) unless user

    link_user(user)
  rescue ActiveRecord::RecordNotUnique
    User.find_by(provider: auth.provider, uid: auth.uid)
  end

  # Links an account found by its email. Only an account with no provider is linked: one already linked to this
  # Google identity was found by the uid lookup, so any link here belongs to another identity and is never replaced,
  # and nobody is signed in. For an unlinked account Google's verified email proves ownership, so a link that does
  # not save still signs them in: the next Google sign-in finds them by email again.
  def link_user(user)
    if user.provider.present?
      Rails.logger.warn(
        "Google sign-in refused for user #{user.id}: the account is linked to another identity (uid #{uid_digest})"
      )
      return
    end

    unless user.update(provider: auth.provider, uid: auth.uid)
      Rails.logger.warn("Google account linking failed for user #{user.id}: #{error_summary(user)}")
    end
    user
  end

  # An unsaved user is truthy, so it is turned into nil here: the caller would otherwise report a sign-in that never
  # happened.
  def create_user(email)
    user = User.create(provider: auth.provider, uid: auth.uid, email: email, password: User.random_password)
    return user if user.persisted?

    Rails.logger.warn("Google sign-up failed for uid #{uid_digest}: #{error_summary(user)}")
    nil
  end

  # Enough to match log lines to one Google account without writing its id to the logs.
  def uid_digest
    Digest::SHA256.hexdigest(auth.uid)[0, 12]
  end

  def error_summary(user)
    user.errors.map { |error| "#{error.attribute} #{error.type}" }.join(", ")
  end
end
