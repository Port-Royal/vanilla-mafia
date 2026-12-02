# The client id of a journal event an undo deleted. The game keeps knowing it, so a late duplicate of the request that
# wrote the event cannot write it back: a batch treats a tombstoned client id as already saved.
class GameProtocolTombstone < ApplicationRecord
  belongs_to :game

  validates :client_id, presence: true, uniqueness: { scope: :game_id }
  validates :action_id, presence: true
  validates :deleted_at, presence: true
end
