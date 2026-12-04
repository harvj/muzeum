class ListeningCapture < ApplicationRecord
  def self.read_only?
    ENV["MUZEUM_NATIVE_CAPTURE_READ_ONLY"] == "1"
  end

  belongs_to :user
  belongs_to :release, optional: true
  belongs_to :previous, class_name: "ListeningCapture", optional: true
  has_one :replacement, class_name: "ListeningCapture", foreign_key: :previous_id, inverse_of: :previous
  has_many :plays, class_name: "Scrobble", dependent: :restrict_with_exception
end
