module NativeListening
  class Capture
    Error = Class.new(StandardError)
    KEY = /\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/
    LOCAL_MINUTE = /\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}\z/

    def self.record!(listener:, fields:, previous: nil, reverse: false)
      raise Error, "Native listening is temporarily read-only" if ListeningCapture.read_only?

      key = fields.fetch(:request_key, "").to_s
      raise Error, "Invalid submission key" unless KEY.match?(key)

      input = fields.slice(:local_time, :zone, :release_id, :recording_id, :slot_ids).to_h
        .stringify_keys.merge("reverse" => reverse)
      listener.with_lock do
        existing = listener.listening_captures.find_by(request_key: key)
        if existing
          raise Error, "This submission key was used for different listening details" unless
            existing.previous_id == previous&.id && existing.evidence.fetch("input") == input
          return existing
        end
        if previous && (previous.user_id != listener.id || previous.replacement || previous.evidence.dig("input", "reverse"))
          raise Error, "This capture is no longer current"
        end

        release, recordings = program(input) unless reverse
        time = start_time(input) unless reverse
        capture = listener.listening_captures.create!(release: release || previous&.release, previous:, request_key: key,
          evidence: { "input" => input, "recording_ids" => Array(recordings).map(&:id), "start_precision" => "approximate_minute" })
        append_plays(capture, recordings, time) unless reverse
        previous&.plays&.each { |play| PlayExclusion.create_or_find_by!(user: listener, scrobble: play) }
        capture
      end
    end

    def self.program(input)
      if input["release_id"].present? && input["recording_id"].blank?
        release = Release.where.not(catalog_verified_at: nil).find(input["release_id"])
        ids = Array(input["slot_ids"]).map { |id| Integer(id.to_s, 10) }
        raise Error, "Select at least one track" if ids.empty?
        raise Error, "Select each track position only once" unless ids.uniq == ids
        slots = release.catalog_track_slots.base_sequence.where(id: ids).includes(recording: :canonical_membership).index_by(&:id)
        raise Error, "Choose tracks in this release's core program" unless slots.size == ids.size
        [ release, ids.map { |id| slots.fetch(id).recording } ]
      elsif input["recording_id"].present? && input["release_id"].blank?
        [ nil, [ Recording.find(input["recording_id"]) ] ]
      else
        raise Error, "Choose a release or recording"
      end
    rescue ActiveRecord::RecordNotFound, ArgumentError
      raise Error, "Choose an existing recording or release program"
    end

    def self.start_time(input)
      local = input["local_time"].to_s
      zone_name = input["zone"].to_s
      raise Error, "Enter a listening date, time, and time zone" unless LOCAL_MINUTE.match?(local) && zone_name.bytesize <= 100

      day = Date.iso8601(local.first(10))
      raise Error, "Enter a valid listening date" unless day.year.between?(1, 9998)

      wall = Time.iso8601("#{local}:00Z")
      zone = TZInfo::Timezone.get(zone_name)
      periods = zone.periods_for_local(wall)
      raise Error, "Choose a time outside the clock change" unless periods.one?

      wall - periods.first.utc_total_offset
    rescue TZInfo::InvalidTimezoneIdentifier, ArgumentError
      raise Error, "Enter a valid listening date, time, and time zone"
    end

    def self.append_plays(capture, recordings, start)
      anchor = start
      duration_chain_known = true
      recordings.each_with_index do |recording, index|
        precision = if index.zero?
          "approximate_minute"
        elsif duration_chain_known
          "estimated"
        else
          "unknown_offset"
        end
        capture.plays.create!(user: capture.user, recording:, played_at: anchor,
          payload: { "artist_name" => recording.artists.map(&:name).join(", "), "track_name" => recording.title,
            "album_name" => capture.release&.title, "native_position" => index + 1, "time_precision" => precision })
        duration = recording.canonical_duration_ms
        duration_chain_known &&= duration.present?
        anchor += duration.fdiv(1000) if duration_chain_known
      end
    end
    private_class_method :append_plays, :start_time, :program
  end
end
