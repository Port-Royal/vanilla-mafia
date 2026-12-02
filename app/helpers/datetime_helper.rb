module DatetimeHelper
  def format_datetime(value)
    DatetimeFormatter.call(value, type: :datetime)
  end

  def format_date(value)
    DatetimeFormatter.call(value, type: :date)
  end

  def format_time(value)
    DatetimeFormatter.call(value, type: :time)
  end
end
