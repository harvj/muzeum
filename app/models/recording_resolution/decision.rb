module RecordingResolution
  class Decision < ApplicationRecord
    belongs_to :song, optional: true

    after_create_commit -> { Dashboard.invalidate(user_id) }, if: :user_id?

    self.table_name = "resolution_decisions"
  end
end
