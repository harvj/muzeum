class PlayExclusion < ApplicationRecord
  belongs_to :user
  belongs_to :scrobble

  attr_readonly :user_id, :scrobble_id, :created_at
end
