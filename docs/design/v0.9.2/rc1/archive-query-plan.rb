abort "Run against a disposable Rails test database" unless Rails.env.test?

require Rails.root.join("spec/support/archive_scale")
include ArchiveScale
results = {}
Scrobble.transaction do
  user = User.create!(oidc_issuer: OidcClient::ISSUER, oidc_subject: "plays-plan-#{SecureRandom.hex(4)}")
  account = LastfmAccount.associate!(user, "plays-plan-#{SecureRandom.hex(4)}")
  seed_archive_at_scale(user)
  grant = user.user_lastfm_accounts.active.where(lastfm_account_id: account.id)
  source = Scrobble.where(lastfm_account_id: account.id).where(grant.arel.exists)
  target = Recording.create!(title: "Representative assigned surface", mbid: SecureRandom.uuid)
  RecordingResolution::Ledger.record!(listener: user, scrobble: source.order(played_at: :desc).first,
    scope: :surface, mode: "resolved", reason: "Disposable plan", recording: target)
  Scrobble.connection.execute("ANALYZE scrobbles")
  all = source.visible_to(user)
  unresolved = RecordingResolution::Ledger.effective(user).merge(source).unscope(:select)
    .where("effective_resolution.recording_id IS NULL")
  columns = %i[id lastfm_account_id played_at payload]
  search = unresolved.where(<<~SQL, pattern: "%Track 1337%")
    payload->>'artist_name' ILIKE :pattern OR payload->>'track_name' ILIKE :pattern OR payload->>'album_name' ILIKE :pattern
  SQL
  {
    latest: all.order(played_at: :desc, id: :desc).limit(51).select(*columns),
    unresolved: unresolved.order(played_at: :desc, id: :desc).limit(51).select(*columns),
    previous_day: unresolved.where(played_at: ...Time.utc(2025, 12, 25)).order(played_at: :desc).limit(1).select(:played_at),
    sparse_search: search.where(played_at: ...Time.utc(2025, 12, 25)).order(played_at: :desc, id: :desc).limit(51).select(*columns)
  }.each do |name, scope|
    plans = 3.times.map do
      data = Scrobble.uncached do
        Scrobble.connection.select_value("EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) #{scope.to_sql}")
      end
      JSON.parse(data).sole
    end
    results[name] = { execution_ms: plans.map { |plan| plan.fetch("Execution Time") }, plan: plans.last.fetch("Plan") }
  end
  raise ActiveRecord::Rollback
end
puts JSON.pretty_generate(results)
