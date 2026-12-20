class AllowNullAuthorOnNewsAndGameBreakdowns < ActiveRecord::Migration[8.1]
  # A user who cancels their account (or is deleted in Avo) leaves their news and breakdowns behind: the content is
  # the club's, so the author is nullified instead of blocking the deletion (#1403). Rows written from now on still
  # get an author, which the models check when it is set.
  def up
    change_column_null :news, :author_id, true
    change_column_null :game_breakdowns, :author_id, true
  end

  def down
    raise ActiveRecord::IrreversibleMigration,
          "news and game_breakdowns may hold rows whose author was deleted; their authors cannot be restored"
  end
end
