class MusicbrainzContributionDraft < ApplicationRecord
  belongs_to :user
  belongs_to :scrobble
end
