module SongsHelper
  def song_recording_label(recording, source: {})
    [ recording.title, song_recording_details(recording, source:) ].compact.join(" · ")
  end

  def play_recording_publication(recording, selection)
    recording.admitted_releases.select(&:catalog_verified_at).min_by do |release|
      [ selection.date(release).iso || "9999", release.id ]
    end
  end

  def song_recording_details(recording, source: {})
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
    details.compact.uniq.join(" · ").presence
  end
end
