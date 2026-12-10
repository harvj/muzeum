module LandingHelper
  def landing_percentage(count, total)
    total.positive? ? 100.0 * count / total : 0
  end
end
