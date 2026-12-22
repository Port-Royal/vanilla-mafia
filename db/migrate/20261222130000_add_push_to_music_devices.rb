class AddPushToMusicDevices < ActiveRecord::Migration[8.1]
  # The FCM token of a MafHost install and the times that throttle its pushes (gh-1443). A token re-registered under
  # another API token moves there, so a token belongs to one device at most.
  def change
    change_table :music_devices, bulk: true do |t|
      t.string :fcm_token, limit: 4096
      t.datetime :fcm_token_registered_at
      t.string :app_version, limit: 32
      t.datetime :last_pushed_at
      t.datetime :last_reminded_at
      t.index :fcm_token, unique: true
    end
  end
end
