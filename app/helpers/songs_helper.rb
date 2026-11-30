module SongsHelper
  def song_recording_label(recording, source: {})
    details = []
    details << source["disambiguation"].presence
    Array(source["relationships"]).each do |relation|
      if relation["target_type"] == "place"
        details << relation.dig("target", "name").presence
        details << relation["begin"].presence
      elsif relation["target_type"] == "work" && relation["type"] == "performance"
        details << relation["begin"].presence
      end
    end
    details << recording_duration(recording.duration_ms) if recording.duration_ms
    [ recording.title, *details.compact.uniq ].join(" · ")
  end
end
