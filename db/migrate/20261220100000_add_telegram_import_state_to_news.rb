class AddTelegramImportStateToNews < ActiveRecord::Migration[8.1]
  # telegram_import_digest: SHA-256 of the title and body a Telegram import wrote, so a later edit of the source
  # message rewrites the draft only while nobody has changed it. Existing news stays NULL and is never rewritten.
  # editors_notification_pending: set in the transaction that creates a draft, cleared once the editors were notified,
  # so a retried import notifies them when the first attempt failed after commit. Existing news defaults to false.
  def change
    add_column :news, :telegram_import_digest, :string
    add_column :news, :editors_notification_pending, :boolean, null: false, default: false
  end
end
