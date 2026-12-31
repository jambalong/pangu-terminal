class DropRate < ApplicationRecord
  # SOL3 phases the game (and therefore the app) knows about. Used by drop rate
  # validation, the user's profile validation, the dashboard dropdown and the API.
  SOL3_PHASES = (1..8).freeze

  belongs_to :source

  validates :sol3_phase, presence: true, numericality: { only_integer: true, in: SOL3_PHASES }
  validates :rarity, presence: true, numericality: { only_integer: true, in: 1..5 }
  validates :avg_quantity, presence: true, numericality: { greater_than: 0 }
  validates :source_id, uniqueness: { scope: [ :sol3_phase, :rarity, :material_type ] }

  # { [ source_id, material_type ] => { rarity => average per run } }, at the newest phase
  # with data up to the player's. For one place: source.drop_rates.averages(phase).
  def self.averages(sol3_phase)
    where(sol3_phase: ..sol3_phase)
      .pluck(:source_id, :material_type, :sol3_phase, :rarity, :avg_quantity)
      .group_by { |source_id, type, *| [ source_id, type ] }
      .transform_values do |rows|
        newest = rows.map(&:third).max
        rows.select { |row| row.third == newest }.to_h { |row| row.last(2) }
      end
  end
end
