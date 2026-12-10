namespace :musical_identity do
  desc "Queue a bounded range of Artists for automatic shared colors (AFTER_ID, LIMIT, optional REFRESH=1 or RETAINED_ONLY=1)"
  task enrich_artists: :environment do
    after_id = Integer(ENV.fetch("AFTER_ID", "0"))
    limit = Integer(ENV.fetch("LIMIT", "10"))
    abort "Use a nonnegative Artist cursor and a limit of 1–25" unless after_id >= 0 && limit.between?(1, 25)

    artists = Artist.where("id > ?", after_id).order(:id).limit(limit).to_a
    policy = MusicalIdentity::AutomaticAssignment
    deliberate = MusicalIdentityDecision.latest_for(artists)
    rejected = policy.legacy_rejections(artists.map(&:id))
    policy.mbids(artists).each do |artist, mbid|
      next unless mbid
      next if deliberate.key?([ "Artist", artist.id ])
      next if rejected.include?(artist.id)

      request = CatalogImport.request!(policy::KIND, artist.id, { "refresh" => ENV["REFRESH"] == "1", "retained_only" => ENV["RETAINED_ONLY"] == "1" })
      request.dispatch
      puts "Queued Artist #{artist.id}: import #{request.id}"
    end
    puts "Next cursor: #{artists.last&.id || after_id}"
  end
end
