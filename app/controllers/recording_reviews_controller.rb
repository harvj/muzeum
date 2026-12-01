class RecordingReviewsController < ApplicationController
  before_action :authorized_recording
  rescue_from ArgumentError, ActiveRecord::RecordInvalid, ActiveRecord::StaleObjectError, with: :review_error

  def identity
    @contextual_merge = params[:resolution_return].present?
    @offered_recordings = offered_recordings if @contextual_merge
    @selected_recordings = selected_recordings
    @query = params.fetch(:q, @recording.title).to_s.strip.first(100)
    matches = Recording.where("recordings.title ILIKE ?", "%#{Recording.sanitize_sql_like(@query)}%")
      .where.not(id: @recording.id)
    @matches = matches.joins(:admitted_releases).where.not(releases: { catalog_verified_at: nil })
      .distinct.includes(:admitted_releases).order(:title, :id).limit(30) if !@contextual_merge && @query.present?
    @review = RecordingReconciliation.preview(@selected_recordings)
    @duration_options = @review.fetch(:durations)
    @separate_groups = EffectiveRecordingMembership.ids_for(@review.fetch(:members).map(&:id)).uniq.many?
    @head = EffectiveRecordingMembership.find_by(recording: @recording)&.recording_reconciliation
    records = @review.fetch(:members)
    plays = RecordingResolution::Ledger.for_recordings(current_user, records.map(&:id))
    @plays = CatalogListening.new(plays).total
    @slots = CatalogTrackSlot.where(recording: records).includes(:release).group_by(&:recording_id)
    @song_conflict = @review.fetch(:song_heads).filter_map(&:last).uniq.many?
    release_ids = @slots.values.flatten.map(&:release).select(&:catalog_verified_at).uniq.index_by(&:id)
    memberships = ReleaseConfigurationSelection.new(current_user, release_ids.keys).memberships(project: false)
    current = @review[:projection].to_h { |row| row.values_at("recording_id", "survivor_id") }
    raw_counts = plays.joins("JOIN resolution_decisions historical_target ON historical_target.id = effective_resolution.id")
      .group("historical_target.recording_id").count(:id)
    @release_counts = memberships.group_by(&:first).filter_map do |id, pairs|
      relevant = pairs.map(&:last) & records.map(&:id)
      next if relevant.empty?

      effective = relevant.map { |recording_id| current.fetch(recording_id, recording_id) }.uniq
      before = raw_counts.sum { |target_id, count| effective.include?(current.fetch(target_id, target_id)) ? count : 0 }
      [ release_ids.fetch(id), before, @plays.plays ]
    end
    if @head
      @reverse_review = RecordingReconciliation.preview(Recording.where(id: @head.after_memberships.pluck("recording_id")).to_a)
      prior = @head.before_memberships.to_h { |row| row.values_at("recording_id", "survivor_id") }
      @reversal_counts = raw_counts.each_with_object(Hash.new(0)) do |(id, count), totals|
        totals[prior.fetch(id, id)] += count if @reverse_review[:members].any? { |member| member.id == id }
      end
      scope = @reverse_review[:members].map(&:id)
      @reversal_releases = memberships.group_by(&:first).filter_map do |id, pairs|
        relevant = pairs.map(&:last) & scope
        next if relevant.empty?

        effective = relevant.map { |raw_id| prior.fetch(raw_id, raw_id) }.uniq
        [ release_ids.fetch(id), @reversal_counts.slice(*effective).values.sum ]
      end
    end
  end

  def reconcile
    survivor = Integer(params[:survivor_id], 10)
    duration = params[:duration_source_id].presence&.then { |value| Integer(value, 10) } || survivor
    RecordingReconciliation.reconcile!(user: current_user, recordings: selected_recordings, survivor_id: survivor,
      duration_source_id: duration, reason: params[:reason].to_s.strip, expected: params[:expected])
    redirect_to resolution_return_path || recording_path(survivor), notice: "Recording identity reconciled.", status: :see_other
  end

  def reverse
    reconciliation = EffectiveRecordingMembership.find_by!(recording: @recording).recording_reconciliation
    reconciliation.reverse!(user: current_user, reason: params[:reason].to_s.strip, expected: params[:expected])
    redirect_to recording_path(@recording), notice: "Recording reconciliation reversed.", status: :see_other
  end

  def description
    @history = RecordingDescriptionDecision.where(recording: @recording).order(id: :desc).limit(25).includes(:user)
  end

  def describe
    text = if params[:restore].present?
      RecordingDescriptionDecision.where(recording: @recording).find(params[:restore]).description
    else
      params[:description]
    end
    RecordingDescriptionDecision.record!(user: current_user, recording: @recording, description: text,
      expected: params[:head].presence&.then { |value| Integer(value, 10) })
    redirect_to recording_path(@recording), notice: "Recording description saved.", status: :see_other
  end

  private

  def authorized_recording
    raise ActiveRecord::RecordNotFound unless current_user.managed_archive_grants.exists?

    @recording = Recording.find(params[:id])
  end

  def offered_recordings
    ids = Array(params[:with]).first(20).map { |id| Integer(id, 10) }
    recordings = Recording.find([ @recording.id, *ids ].uniq)
    if params[:resolution_return].present? && !recordings.all?(&:verified_release_membership?)
      raise ActiveRecord::RecordNotFound
    end

    recordings
  end

  def selected_recordings
    offered = @offered_recordings || offered_recordings
    return offered unless params[:resolution_return].present? && params.key?(:selected)

    ids = Array(params[:selected]).map { |id| Integer(id, 10) }.uniq
    raise ArgumentError, "Choose recordings from the proposed list" if (ids - offered.map(&:id)).any?

    offered.select { |recording| ids.include?(recording.id) }
  end

  def resolution_return_path
    token = params[:resolution_return].presence
    return unless token

    observation, options = Rails.application.message_verifier(:recording_merge_return).verified(token, purpose: current_user.id)
    resolution_surface_path(observation, **options.symbolize_keys, anchor: "review-candidates") if observation
  end

  def review_error(error)
    target = action_name == "describe" ? recording_description_path(@recording) : recording_identity_path(@recording, with: params[:with], selected: params[:selected], resolution_return: params[:resolution_return])
    redirect_to target, alert: error.is_a?(ArgumentError) ? error.message : "Review the latest catalog state and try again.", status: :see_other
  end
end
