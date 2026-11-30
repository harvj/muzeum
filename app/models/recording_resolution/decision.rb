module RecordingResolution
  class Decision < ApplicationRecord
    belongs_to :song, optional: true

    self.table_name = "resolution_decisions"
  end
end
