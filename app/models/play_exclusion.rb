class PlayExclusion < ApplicationRecord
  belongs_to :user
  belongs_to :scrobble

  after_commit -> { RecordingResolution::Dashboard.invalidate(user_id) }, on: %i[create destroy]

  attr_readonly :user_id, :scrobble_id, :created_at
end
