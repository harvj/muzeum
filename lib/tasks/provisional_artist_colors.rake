namespace :musical_identity do
  desc "Queue a bounded range of Artists for provisional colors (AFTER_ID, LIMIT, optional REFRESH=1)"
  task enrich_artists: :environment do
    after_id = Integer(ENV.fetch("AFTER_ID", "0"))
    limit = Integer(ENV.fetch("LIMIT", "10"))
    abort "Use a nonnegative Artist cursor and a limit of 1–25" unless after_id >= 0 && limit.between?(1, 25)

    artists = Artist.where("id > ?", after_id).order(:id).limit(limit).to_a
    policy = MusicalIdentity::Provisional
    deliberate = MusicalIdentityDecision.latest_for(artists)
    reviewed = policy.latest(policy::REVIEW_TYPE, artists.map(&:id))
    policy.mbids(artists).each do |artist, mbid|
      next unless mbid
      next if deliberate[[ "Artist", artist.id ]]&.colors&.present?
      next if reviewed[artist.id]&.evidence&.fetch("action") == "reject"

      request = CatalogImport.request!(policy::KIND, artist.id, { "refresh" => ENV["REFRESH"] == "1" })
      request.dispatch
      puts "Queued Artist #{artist.id}: import #{request.id}"
    end
    puts "Next cursor: #{artists.last&.id || after_id}"
  end
end
