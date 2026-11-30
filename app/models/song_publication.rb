class SongPublication < ApplicationRecord
  belongs_to :song
  belongs_to :user
  belongs_to :resolution_assessment, class_name: "RecordingResolution::Assessment", optional: true

  validates :title, :date, :url, :reason, presence: true
  validates :title, :reason, length: { maximum: 500 }
  validates :url, length: { maximum: 2000 }, format: { with: /\Ahttps:\/\/[^\s]+\z/i }
  validate do
    parts = date.to_s.split("-")
    valid = date.to_s.match?(/\A\d{4}(?:-\d{2}(?:-\d{2})?)?\z/) &&
      Date.valid_date?(*[ parts[0], parts[1] || "01", parts[2] || "01" ].map(&:to_i))
    errors.add(:date, "must be a supported publication date with its source precision") unless valid
  end
  # A year or month is a range, so overlapping sources do not establish order.
  def possible_dates
    day = Date.iso8601([ *date.split("-"), "01", "01" ].first(3).join("-"))
    finish = case date.length
    when 4 then day.end_of_year
    when 7 then day.end_of_month
    else day
    end
    day..finish
  end
end
