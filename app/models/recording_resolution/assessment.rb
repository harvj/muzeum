module RecordingResolution
  class Assessment < ApplicationRecord
    INTERPRETATION_VERSION = "workspace-evidence-v6".freeze

    REUSABLE_DISCOVERY_VERSIONS = [ "workspace-evidence-v4", "workspace-evidence-v5", INTERPRETATION_VERSION ].freeze

    self.table_name = "resolution_assessments"
  end
end
