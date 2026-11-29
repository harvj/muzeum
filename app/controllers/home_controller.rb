class HomeController < ApplicationController
  def show
    load_dashboard(before: params[:before])
  end

  def updates
    @account = current_user.source_account
    return head :no_content if @account && params[:version] == dashboard_version
    load_dashboard
    render turbo_stream: turbo_stream.replace("archive_dashboard", partial: "home/dashboard")
  end

  def summary
    @account = current_user.source_account
    @count, @earliest, @latest, @artists, @albums, @tracks = archive_statistics
  end

  def remove_play
    @account = current_user.source_account
    raise ActiveRecord::RecordNotFound unless @account

    @account.with_lock do
      grant = current_user.managed_archive_grants.where(lastfm_account_id: @account.id)
      raise ActiveRecord::RecordNotFound unless owned_archive? && grant.lock.first

      play = source_observations.find(params[:id])
      PlayExclusion.create_or_find_by!(user: current_user, scrobble: play)
    end
    respond_to do |format|
      format.turbo_stream do
        @play_removed = true
        load_dashboard(before: params[:before])
        render turbo_stream: turbo_stream.replace("archive_dashboard", partial: "home/dashboard")
      end
      format.html do
        redirect_to archive_path(q: params[:q].presence, before: params[:before].presence),
          notice: "One play removed from your listening history.", status: :see_other
      end
    end
  rescue ActiveRecord::RecordInvalid
    redirect_to archive_path(q: params[:q].presence, before: params[:before].presence),
      alert: "The play could not be removed. Try again.", status: :see_other
  end

  private

  def owned_archive?
    @account&.archive_user_id == current_user.id
  end

  def exclusion_version
    @exclusion_version ||= PlayExclusion.where(user: current_user).maximum(:id) || 0
  end

  def dashboard_version
    stamp = @account.updated_at.iso8601(6)
    exclusion_version.zero? ? stamp : "#{stamp}/#{exclusion_version}"
  end

  def archive_statistics
    observations = source_observations.visible_to(current_user)
    latest_id = source_observations.order(id: :desc).pick(:id)
    return [ 0, nil, nil, 0, 0, 0 ] unless latest_id

    Rails.cache.fetch([ "plays-summary-v1", current_user.id, @account.id, latest_id, exclusion_version ], expires_in: 1.day) do
      source = observations.where(id: ..latest_id)
      groups = source.select(<<~SQL).group(Arel.sql("GROUPING SETS ((), (artist), (artist, album), (artist, track))"))
        payload->>'artist_name' AS artist, payload->>'album_name' AS album, payload->>'track_name' AS track,
        GROUPING(payload->>'artist_name', payload->>'album_name', payload->>'track_name') AS level,
        COUNT(*) AS plays, MIN(played_at) AS earliest, MAX(played_at) AS latest
      SQL
      Scrobble.from(groups, :source_groups).pick(
        Arel.sql("MAX(plays) FILTER (WHERE level = 7)"),
        Arel.sql("MAX(earliest) FILTER (WHERE level = 7)"),
        Arel.sql("MAX(latest) FILTER (WHERE level = 7)"),
        Arel.sql("COUNT(*) FILTER (WHERE level = 3 AND NULLIF(artist, '') IS NOT NULL)"),
        Arel.sql("COUNT(*) FILTER (WHERE level = 1 AND NULLIF(album, '') IS NOT NULL)"),
        Arel.sql("COUNT(*) FILTER (WHERE level = 2 AND NULLIF(track, '') IS NOT NULL)")
      )
    end
  end

  def source_observations
    return Scrobble.none unless @account

    # Check the grant once so PostgreSQL can seek directly in this account's chronological index.
    grant = current_user.user_lastfm_accounts.active.where(lastfm_account_id: @account.id)
    Scrobble.where(lastfm_account_id: @account.id).where(grant.arel.exists)
  end

  def load_dashboard(before: nil)
    @account ||= current_user.source_account
    @query = params[:q].to_s.strip.first(100)
    observations = source_observations.visible_to(current_user)
    if @query.present?
      pattern = "%#{Scrobble.sanitize_sql_like(@query)}%"
      observations = observations.where(<<~SQL, pattern:)
        payload->>'artist_name' ILIKE :pattern OR payload->>'track_name' ILIKE :pattern
          OR payload->>'album_name' ILIKE :pattern
      SQL
    end
    @recent, @next_page = ListeningPage.fetch(observations, before:, cursor_scope: source_observations)
    @before = before
    @dashboard_version = dashboard_version if @account && before.blank?
    @first_page = before.blank?
    @recent_recordings, @recent_releases = ListeningPage.catalog(@recent, RecordingResolution::Ledger.effective(current_user))
    @release_selection = ReleaseConfigurationSelection.new(current_user, @recent_releases.values.flatten.map(&:id).uniq)
    @musical_identities, @inherited_musical_identities = MusicalIdentityDecision.presentation_for(@recent_recordings.values.compact.uniq)
    @can_manage_account = @account && current_user.managed_archive_grants.exists?(lastfm_account_id: @account.id)
    @can_remove_plays = owned_archive? && @can_manage_account
    @ownership = ListeningProfile.find_by(lastfm_account: @account, owner: current_user) if @account
    @run = @account&.import_runs&.order(created_at: :desc)&.first if @can_manage_account
  end
end
