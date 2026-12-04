module RecordingResolution
  class Investigation
    KIND = "recording_investigation"
    VERSION = Ledger::VERSION

    def self.enabled?
      CatalogImport.worker_enabled? && (!Rails.env.production? || ENV["MUZEUM_RESOLUTION_INVESTIGATION"] == "1")
    end

    def initialize(listener, observation)
      @listener, @observation = listener, observation
      @claims = observation.payload.slice(*PilotRunner::CLAIM_FIELDS)
    end

    def group(surface)
      return unless surface

      Group.find_by(surface_id: surface.id, version: VERSION, claims: @claims)
    end

    def request(refresh: false, manual_mbid: nil, release_mbid: nil, provenance_mbid: nil, provenance_assessment_id: nil, reassessment: nil, automatic: false, contribution_draft: nil, contribution_scope: nil, retry_contribution_id: nil, approved_contribution_edition: nil)
      return unless self.class.enabled? || (refresh && !automatic && CatalogImport.worker_enabled?)
      return if manual_mbid.nil? && @observation.payload.values_at("artist_name", "track_name").any?(&:blank?)

      created = nil
      request = ActiveRecord::Base.transaction do
        @listener.managed_archive_grants.lock.find_by!(lastfm_account_id: @observation.lastfm_account_id)
        surface = Ledger.attach!(@observation)
        group = Group.create_or_find_by!(surface_id: surface.id, version: VERSION, claims: @claims)
        if reassessment
          next unless reassessment.group_id == group.id
          latest = Assessment.where(group_id: group.id).order(id: :desc).first
          next if automatic && (latest != reassessment || latest.version == Assessment::INTERPRETATION_VERSION)

          reassessment = latest
        end
        if contribution_draft
          prior = CatalogImport.where(kind: KIND, entity_id: group.id)
            .where("context @> ?", { contribution_draft_id: contribution_draft.id }.to_json).order(id: :desc).first
          next prior if prior && (retry_contribution_id != prior.id || prior.active? ||
            prior.context["contribution_resolved"] || prior.context["release_mbid"] != release_mbid)
          next if retry_contribution_id && !prior
        end
        previous = CatalogImport.latest(KIND, group.id)
        if previous
          next previous unless refresh
          next previous if automatic && previous.context["reassessment_id"] == reassessment&.id && !previous.active?

          previous.with_lock do
            if previous.expired_investigation?
              previous.update!(state: "failed", failure: "Investigation expired before completion.",
                lease_token: nil, lease_until: nil)
            end
          end
          if previous.active?
            created = previous unless reassessment || previous.investigation_queue_state
            next previous
          end
        end

        context = { "observation_id" => @observation.id, "requester_id" => @listener.id, "refresh" => refresh,
          "manual_mbid" => manual_mbid, "release_mbid" => release_mbid }
        if manual_mbid
          preceding = Assessment.where(group_id: group.id).where.not("evidence ? 'manual_identifier'").order(id: :desc).first
          context["preceding_assessment_id"] = preceding.id if preceding
        end
        if contribution_draft
          context["contribution_draft_id"] = contribution_draft.id
          context["contribution_scope"] = contribution_scope
          context["approved_contribution_edition"] = approved_contribution_edition if approved_contribution_edition
        end
        context["reassessment_id"] = reassessment.id if reassessment
        context["retry_failed_investigation"] = true if refresh && previous&.state == "failed"
        if provenance_mbid
          context.merge!("provenance_mbid" => provenance_mbid, "provenance_assessment_id" => provenance_assessment_id)
        end
        created = CatalogImport.request!(KIND, group.id, context)
      end
      created&.dispatch
      request
    end
  end
end
