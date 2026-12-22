# One MafHost install, which is one API token: the keys its library holds, reported as a whole by PUT inventory.
class MusicDevice < ApplicationRecord
  belongs_to :api_token
  has_many :music_library_entries, dependent: :delete_all
end
