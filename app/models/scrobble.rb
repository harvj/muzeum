class Scrobble < ApplicationRecord
  scope :visible_to, ->(listener) {
    excluded = PlayExclusion.where(user_id: listener.id)
      .where(PlayExclusion.arel_table[:scrobble_id].eq(arel_table[:id]))
    where.not(excluded.arel.exists)
  }

  belongs_to :user
  belongs_to :lastfm_account, optional: true
  belongs_to :listening_capture, optional: true
  before_validation { self.lastfm_account ||= user&.source_account unless listening_capture_id }

  scope :native_for, ->(listener) { where(user_id: listener.id).where.not(listening_capture_id: nil) }

  def native?
    listening_capture_id.present?
  end
  belongs_to :recording, optional: true
  belongs_to :recording_surface, optional: true
end
