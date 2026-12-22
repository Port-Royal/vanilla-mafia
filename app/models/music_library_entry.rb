# A track key a device's library holds; any well-formed key, also of services the user has not connected. Written
# only by Music::InventoryService, which checks every key before it stores the set.
class MusicLibraryEntry < ApplicationRecord
  belongs_to :music_device
end
