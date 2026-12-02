module ApiTokensHelper
  # "Создан 28.11.2026 · Использован сегодня в 18:04", in the user's date format and time zone.
  def api_token_status(token)
    used = if token.last_used_at
      t("api_tokens.status.used", time: api_token_moment(token.last_used_at))
    else
      t("api_tokens.status.never_used")
    end
    "#{t("api_tokens.status.created", date: api_token_day(token.created_at))} · #{used}"
  end

  private

  def api_token_day(value)
    api_token_today?(value) ? t("api_tokens.status.today") : format_date(value)
  end

  def api_token_moment(value)
    api_token_today?(value) ? t("api_tokens.status.today_at", time: format_time(value)) : format_datetime(value)
  end

  def api_token_today?(value)
    format_date(value) == format_date(Time.current)
  end
end
