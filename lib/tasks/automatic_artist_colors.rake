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

namespace :musical_identity do
  desc "Inspect reset evidence and optionally queue a bounded batch (THROUGH_ID, AFTER_ID, LIMIT, QUEUE=1)"
  task prepare_artist_reset: :environment do
    through = Integer(ENV.fetch("THROUGH_ID"))
    cursor = Integer(ENV.fetch("AFTER_ID", "0"))
    limit = Integer(ENV.fetch("LIMIT", "25"))
    abort "Use a positive upper bound, nonnegative cursor and a limit of 1–25" unless through.positive? && cursor >= 0 && limit.between?(1, 25)

    artists = Artist.where(id: (cursor + 1)..through).order(:id).limit(limit).to_a
    reset = MusicalIdentity::ArtistReset
    results = reset.evaluations(artists)
    queued = []
    if ENV["QUEUE"] == "1"
      results.each do |artist, evidence|
        next unless evidence["outcome"] == "metadata_pending"

        kind = MusicalIdentity::AutomaticAssignment::ACQUISITION_KIND
        previous = CatalogImport.latest(kind, artist.id)
        if previous&.state.in?(%w[failed incomplete]) && ENV["RETRY_FAILED"] != "1"
          warn "Artist #{artist.id} needs review. Last acquisition #{previous.id} ended #{previous.state}: #{previous.failure}"
          next
        end
        request = CatalogImport.request!(kind, artist.id, { "mbid" => evidence.fetch("mbid") })
        request.dispatch
        queued << request.id
      end
    end
    puts JSON.generate(reset.summarize(results).merge("queued_imports" => queued, "next_cursor" => artists.last&.id || cursor))
  end

  desc "Apply the authorized one-time shared Artist reset atomically (THROUGH_ID, APPLY=1)"
  task apply_artist_reset: :environment do
    abort "Set APPLY=1 for the one-time shared Artist reset" unless ENV["APPLY"] == "1"

    puts JSON.generate(MusicalIdentity::ArtistReset.apply!(Integer(ENV.fetch("THROUGH_ID"))))
  end

  desc "Append a reversal of the one-time shared Artist reset (REVERT=1)"
  task revert_artist_reset: :environment do
    abort "Set REVERT=1 to reverse the shared Artist reset" unless ENV["REVERT"] == "1"

    puts JSON.generate("reverted" => MusicalIdentity::ArtistReset.revert!)
  end
end
