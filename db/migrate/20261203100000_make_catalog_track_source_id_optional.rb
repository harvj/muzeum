class MakeCatalogTrackSourceIdOptional < ActiveRecord::Migration[8.1]
  def change
    change_column_null :catalog_track_slots, :track_mbid, true
  end
end
