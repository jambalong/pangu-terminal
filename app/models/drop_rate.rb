class DropRate < ApplicationRecord
  # SOL3 phases the game (and therefore the app) knows about. Used by drop rate
  # validation, the user's profile validation, the dashboard dropdown and the API.
  SOL3_PHASES = (1..8).freeze

  belongs_to :source

  validates :sol3_phase, presence: true, numericality: { only_integer: true, in: SOL3_PHASES }
  validates :rarity, presence: true, numericality: { only_integer: true, in: 1..5 }
  validates :avg_quantity, presence: true, numericality: { greater_than: 0 }
  validates :source_id, uniqueness: { scope: [ :sol3_phase, :rarity, :material_type ] }

  # { [ source_id, material_type ] => { rarity => average per run } }, at the newest
  # phase with data up to the player's.
  def self.averages(source_ids, sol3_phase)
    where(source_id: source_ids, sol3_phase: ..sol3_phase)
      .group_by { |rate| [ rate.source_id, rate.material_type ] }
      .transform_values do |rows|
        newest = rows.map(&:sol3_phase).max
        rows.select { |rate| rate.sol3_phase == newest }.to_h { |rate| [ rate.rarity, rate.avg_quantity ] }
      end
  end
end
