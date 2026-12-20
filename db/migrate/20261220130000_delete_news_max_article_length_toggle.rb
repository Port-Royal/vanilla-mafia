# The news redesign stopped truncating articles on the index, so nothing reads news_max_article_length and it is gone
# from FeatureToggle::KEYS. Its row would stay in the admin's toggle list, do nothing when switched on and fail
# validation on every save.
class DeleteNewsMaxArticleLengthToggle < ActiveRecord::Migration[8.1]
  RETIRED_KEY = "news_max_article_length".freeze

  def up
    execute(delete_sql)
  end

  # The row's state and value are not kept anywhere, and nothing reads the key any more.
  def down
    raise ActiveRecord::IrreversibleMigration
  end

  def delete_sql
    "DELETE FROM feature_toggles WHERE key = #{connection.quote(RETIRED_KEY)}"
  end
end
