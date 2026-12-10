class AddNeutralToMusicalIdentityDecisions < ActiveRecord::Migration[8.1]
  def change
    add_column :musical_identity_decisions, :neutral, :boolean
  end
end
