class Scrobble < ApplicationRecord
  scope :visible_to, ->(listener) {
    excluded = PlayExclusion.where(user_id: listener.id)
      .where(PlayExclusion.arel_table[:scrobble_id].eq(arel_table[:id]))
    where.not(excluded.arel.exists)
  }

  belongs_to :user
  belongs_to :lastfm_account, optional: true
  before_validation { self.lastfm_account ||= user&.source_account }
  belongs_to :recording, optional: true
  belongs_to :recording_surface, optional: true
end
