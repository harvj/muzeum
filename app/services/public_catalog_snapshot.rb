require "fileutils"
require "tempfile"

class PublicCatalogSnapshot
  DIRECTORY = Rails.root.join("storage", "public-catalog").freeze
  CURRENT = "current.json".freeze
  CATALOG = { "Artists" => Artist, "Songs" => Song, "Recordings" => Recording, "Releases" => Release }.freeze
  CHARACTERS = {
    "black" => "Heavy · Intense · Relentless",
    "brown" => "Raw · Gritty · Grounded",
    "salmon" => "Earnest · Melodic · Yearning",
    "pink" => "Vibrant · Playful · Immediate",
    "orange" => "Expansive · Building · Cathartic",
    "yellow" => "Atmospheric · Immersive · Ethereal",
    "light-green" => "Fluid · Expressive · Spontaneous",
    "green" => "Exploratory · Intricate · Unconventional",
    "blue" => "Soulful · Warm · Grooving",
    "purple" => "Rhythmic · Assertive · Lyrical",
    "gray" => "Structured · Synthetic · Pulsating",
    "beige" => "Intimate · Organic · Reflective",
    "neutral" => "Musical identity not yet established"
  }.freeze

  def self.read(directory: DIRECTORY)
    JSON.parse(File.read(directory.join(CURRENT), 8192))
  rescue Errno::ENOENT, JSON::ParserError
    nil
  end

  def self.refresh!(directory: DIRECTORY)
    FileUtils.mkdir_p(directory.join("history"))
    File.open(directory.join("refresh.lock"), File::RDWR | File::CREAT, 0o640) do |lock|
      return unless lock.flock(File::LOCK_EX | File::LOCK_NB)

      snapshot = build
      day = Time.iso8601(snapshot.fetch("captured_at")).utc.to_date.iso8601
      history = directory.join("history", "#{day}.json")
      write(history, snapshot.slice("captured_at", "catalog")) unless history.exist?
      write(directory.join(CURRENT), snapshot)
      snapshot
    end
  end

  def self.build
    ApplicationRecord.with_connection do |connection|
      isolation = :repeatable_read unless connection.transaction_open?
      connection.transaction(isolation:) do
        connection.execute("SET LOCAL statement_timeout = '20s'")
        aggregate
      end
    end
  end

  def self.aggregate
    catalog = CATALOG.transform_values(&:count)
    imported = Scrobble.where.not(lastfm_account_id: nil)
    grants = UserLastfmAccount.active.joins(:user)
      .where(users: { disabled_at: nil, oidc_issuer: OidcClient::ISSUER })
      .where.not(users: { oidc_subject: [ nil, "" ] })
    resolved = grants.distinct.pluck(:user_id).reduce(Scrobble.none) do |scope, user_id|
      accounts = grants.where(user_id:).select(:lastfm_account_id)
      observations = RecordingResolution::Ledger.assigned_observation_ids(User.new(id: user_id), accounts)
      scope.or(Scrobble.where(id: observations))
    end
    {
      "captured_at" => Time.current.utc.iso8601,
      "catalog" => catalog,
      "surfaces" => { "total" => count_surfaces(imported), "resolved" => count_surfaces(imported.merge(resolved)) },
      "character" => character_counts
    }
  end
  private_class_method :aggregate

  def self.count_surfaces(scope)
    fields = RecordingResolution::Ledger::PAYLOAD_FIELDS.map { |key| "scrobbles.payload->>'#{key}'" }
    rows = scope.select("scrobbles.lastfm_account_id", *fields).distinct
    ApplicationRecord.connection.select_value("SELECT COUNT(*) FROM (#{rows.to_sql}) public_surfaces").to_i
  end
  private_class_method :count_surfaces

  def self.character_counts
    primary = CHARACTERS.keys.index_with(0)
    sizes = [ 0, 0, 0 ]
    Artist.find_in_batches do |artists|
      shared, = MusicalIdentityDecision.presentation_for(artists)
      artists.each do |artist|
        colors = shared[[ "Artist", artist.id ]]&.effective_colors || []
        primary[colors.first || "neutral"] += 1
        sizes[colors.size] += 1
      end
    end
    { "primary" => primary, "unassigned" => sizes[0], "single" => sizes[1], "dual" => sizes[2] }
  end
  private_class_method :character_counts

  def self.write(path, payload)
    Tempfile.create(".snapshot-", path.dirname) do |file|
      file.write(JSON.generate(payload))
      file.flush
      file.fsync
      File.rename(file.path, path)
    end
  end
  private_class_method :write
end
