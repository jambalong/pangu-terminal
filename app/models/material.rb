class Material < ApplicationRecord
  CATEGORY_ORDER = [
    "Universal Currency",
    "Resonator EXP Material",
    "Weapon EXP Material",
    "Resonator Ascension Material",
    "Ascension Material",
    "Weapon and Skill Material",
    "Skill Upgrade Material"
  ].freeze

  MATERIAL_TYPE_ORDER = [
    "credit",
    "resonator_exp",
    "weapon_exp",
    "boss_drop",
    "flower",
    "enemy_drop",
    "forgery_drop",
    "weekly_boss_drop"
  ].freeze

  has_many :material_sources
  has_many :sources, through: :material_sources

  validates :name, presence: true, uniqueness: true
  validates :material_type, presence: true
  validates :category, presence: true
  validates :rarity, presence: true, numericality: { only_integer: true, in: 1..5 }
  validates :exp_value, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  scope :index_by_ids, ->(ids) { where(id: ids).index_by(&:id) }
  scope :ordered_categories, -> {
    distinct.pluck(:category).sort_by { |category| CATEGORY_ORDER.index(category) || CATEGORY_ORDER.length }
  }

  # The order players know from the game: by type, then as seeded.
  def sort_key
    [ MATERIAL_TYPE_ORDER.index(material_type) || MATERIAL_TYPE_ORDER.size, id ]
  end

  def snake_case_name
    name.downcase.gsub(/['"#&]/, "").strip.gsub(/[-\s]+/, "_")
  end
end
