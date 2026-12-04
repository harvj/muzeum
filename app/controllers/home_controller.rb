class HomeController < ApplicationController
  def show
    remember_resolution_filter
    load_dashboard
    session[:plays_context] = plays_context
  end

  def updates
    @account = current_user.source_account
    return head :no_content if params[:version] == dashboard_version
    load_dashboard
    session[:plays_context] = plays_context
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

      play = source_observations.where(lastfm_account_id: @account.id).find(params[:id])
      PlayExclusion.create_or_find_by!(user: current_user, scrobble: play)
    end
    respond_to do |format|
      format.turbo_stream do
        @play_removed = true
        load_dashboard
        render turbo_stream: turbo_stream.replace("archive_dashboard", partial: "home/dashboard")
      end
      format.html do
        redirect_to archive_path(params.permit(:q, :date, :before, :resolution).to_h),
          notice: "One play removed from your listening history.", status: :see_other
      end
    end
  rescue ActiveRecord::RecordInvalid
    redirect_to archive_path(params.permit(:q, :date, :before, :resolution).to_h),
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
    stamp = @account&.updated_at&.iso8601(6) || "native"
    capture = native_capture_head
    stamp += "/capture-#{capture}" if capture
    exclusion_version.zero? ? stamp : "#{stamp}/#{exclusion_version}"
  end

  def archive_statistics
    observations = source_observations.visible_to(current_user)
    latest_id = source_observations.order(id: :desc).pick(:id)
    return [ 0, nil, nil, 0, 0, 0 ] unless latest_id

    Rails.cache.fetch([ "plays-summary-v1", current_user.id, @account&.id, latest_id, exclusion_version ], expires_in: 1.day) do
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
    native = Scrobble.native_for(current_user)
    return native unless @account

    # Check the grant once so PostgreSQL can seek directly in this account's chronological index.
    grant = current_user.user_lastfm_accounts.active.where(lastfm_account_id: @account.id)
    imported = Scrobble.where(lastfm_account_id: @account.id).where(grant.arel.exists)
    native_capture_head ? imported.or(native) : imported
  end

  def native_capture_head
    return @native_capture_head if defined?(@native_capture_head)

    @native_capture_head = ListeningCapture.where(user: current_user).maximum(:id)
  end

  def plays_context
    @plays_archive.parameters.stringify_keys.merge("resolution" => (@plays_archive.unresolved? ? "unresolved" : "all"))
  end

  def remember_resolution_filter
    resolution = params[:resolution]
    session[:plays_unresolved] = resolution == "unresolved" if resolution.in?(%w[all unresolved])
  end

  def load_dashboard
    @account ||= current_user.source_account
    zone_name = cookies[:plays_time_zone]
    zone = Time.find_zone(zone_name.presence) if zone_name&.bytesize.to_i <= 100
    @plays_archive = PlaysArchive.new(listener: current_user, source: source_observations,
      query: params[:q], date: params[:date], before: params[:before],
      unresolved: params[:resolution] == "unresolved" || (params[:resolution] != "all" && session[:plays_unresolved] == true),
      zone: zone || Time.find_zone!("UTC"), returning_from_resolution: params[:restore] == "resolved")
    @plays_review_token = Rails.application.message_verifier(:plays_review).generate(plays_context, purpose: current_user.id)
    @query = @plays_archive.query
    @recent = @plays_archive.plays
    @dashboard_version = dashboard_version unless @plays_archive.historical?
    @first_page = !@plays_archive.historical?
    @recent_recordings, @recent_releases = if @plays_archive.unresolved?
      [ {}, {} ]
    else
      ListeningPage.catalog(@recent, RecordingResolution::Ledger.effective(current_user))
    end
    @release_selection = ReleaseConfigurationSelection.new(current_user, @recent_releases.values.flatten.map(&:id).uniq)
    @musical_identities, @inherited_musical_identities = MusicalIdentityDecision.presentation_for(@recent_recordings.values.compact.uniq, listener: current_user)
    @can_manage_account = @account && current_user.managed_archive_grants.exists?(lastfm_account_id: @account.id)
    @can_remove_plays = owned_archive? && @can_manage_account
    @ownership = ListeningProfile.find_by(lastfm_account: @account, owner: current_user) if @account
    @run = @account&.import_runs&.order(created_at: :desc)&.first if @can_manage_account
  end
end
