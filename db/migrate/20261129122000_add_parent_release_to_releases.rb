class AddParentReleaseToReleases < ActiveRecord::Migration[8.0]
  def change
    add_reference :releases, :parent_release, foreign_key: { to_table: :releases }
  end
end
