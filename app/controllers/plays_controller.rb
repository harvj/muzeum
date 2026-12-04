class PlaysController < ApplicationController
  include PlaysReviewNavigation
  before_action :load_play

  def show
    @recording = Recording.includes(:artists, :admitted_releases).find_by(id: @play.effective_recording_id)
    @song = effective_song(@play)
    @possible_imports = imported_plays_on_capture_day if @play.native?
    @surface = RecordingResolution::Workspace.new(current_user).surface(@play) unless @play.native?
    @history = RecordingResolution::Ledger.history(current_user).where(surface_id: @surface&.id,
      scrobble_id: [ nil, @play.id ]).order(id: :desc).limit(30).includes(:song)
    @effective = RecordingResolution::Ledger.history(current_user).find_by(id: @play.effective_recording_decision_id)
    @recording_sources = @song ? SongRecordingDecision.heads.where(song: @song).index_by(&:recording_id) : {}
    @head = RecordingResolution::Ledger.history(current_user).where(surface_id: @surface&.id,
      user_id: current_user.id, scrobble_id: @play.id).order(id: :desc).first
    @versions = if @song
      eligible_recordings(@song).joins(:admitted_releases).where.not(releases: { catalog_verified_at: nil })
        .distinct.includes(:admitted_releases, :artists).order(:title, :id)
    else
      Recording.none
    end
    @artists = (@recording || @versions.first)&.artists || []
    @musical_identities, @inherited_musical_identities = MusicalIdentityDecision.presentation_for(
      [ @recording, *@versions, *@artists ], listener: current_user)
    releases = (@versions.to_a + [ @recording ].compact).flat_map(&:admitted_releases).select(&:catalog_verified_at).uniq
    @release_selection = ReleaseConfigurationSelection.new(current_user, releases.map(&:id))
  end

  def attribute
    return head :unprocessable_entity if @play.native?

    RecordingResolution::Decision.transaction do
      current_user.lock!
      current_user.managed_archive_grants.lock.find_by!(lastfm_account_id: @play.lastfm_account_id)
      @play = RecordingResolution::Ledger.effective(current_user).find(@play.id)
      current_song = effective_song(@play)
      choice = params[:choice].to_s
      mode, attributes = case choice
      when "inherit"
        [ "inherit", {} ]
      when "song_only"
        raise ArgumentError unless current_song
        [ "song_only", { song: current_song } ]
      else
        recording = eligible_recordings(current_song).find_by(id: Integer(choice, 10)) if current_song
        raise ArgumentError unless recording&.verified_release_membership?

        [ "resolved", { recording: } ]
      end
      expected_head = params[:head].presence&.then { |value| Integer(value, 10) }
      current_head = RecordingResolution::Decision.where(user_id: current_user.id, scrobble_id: @play.id).order(id: :desc).first
      raise ActiveRecord::StaleObjectError.new(@play, "attribute play") unless current_head&.id == expected_head
      unchanged = (mode == "resolved" && attributes[:recording].id == @play.effective_recording_id) ||
        (mode == "song_only" && @play.explicit_song_id == current_song.id)
      next if unchanged

      raise ArgumentError if mode == "inherit" && (!current_head || current_head.mode == "inherit")

      RecordingResolution::Ledger.record!(listener: current_user, scrobble: @play, scope: :scrobble, mode:,
        reason: "Individual play attribution", expected_head:, **attributes)
    end
    redirect_to archive_play_path(@play, plays_review: plays_review_token), notice: "Play attribution saved.", status: :see_other
  rescue ActiveRecord::StaleObjectError, ArgumentError
    redirect_to archive_play_path(@play, plays_review: plays_review_token), alert: "Review the current play attribution and try again.", status: :see_other
  end

  private

  def eligible_recordings(song)
    Recording.where(id: EffectiveRecordingMembership.ids_for(song.recordings.ids))
  end

  def effective_song(play)
    return Song.find_by(id: play.explicit_song_id) if play.explicit_song_id

    recording = Recording.find_by(id: play.effective_recording_id)
    return unless recording

    song_id = SongRecordingDecision.heads.where(recording_id: EffectiveRecordingMembership.members_of(recording))
      .where.not(song_id: nil).pick(:song_id)
    Song.find_by(id: song_id)
  end

  def imported_plays_on_capture_day
    evidence = @play.listening_capture.evidence.fetch("input")
    zone = Time.find_zone!(evidence.fetch("zone"))
    date = @play.played_at.in_time_zone(zone).to_date
    from = zone.local(date.year, date.month, date.day)
    next_date = date.next_day
    through = zone.local(next_date.year, next_date.month, next_date.day)
    RecordingResolution::Ledger.for_recordings(current_user, @play.effective_recording_id)
      .where.not(lastfm_account_id: nil).where(played_at: from...through)
      .order(played_at: :desc, id: :desc).limit(10)
  end

  def load_play
    @play = RecordingResolution::Ledger.effective(current_user).find(params[:id])
    @may_manage = !@play.native? && current_user.managed_archive_grants.exists?(lastfm_account_id: @play.lastfm_account_id)
  end
end
