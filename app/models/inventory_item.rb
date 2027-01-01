class InventoryItem < ApplicationRecord
  belongs_to :user, optional: true
  belongs_to :material

  validates :quantity, presence: true, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: QuantityParser::MAX }
  validates :user_id, uniqueness: { scope: :material_id, message: "can only have one inventory item per material" }, if: :user_id
  validates :guest_token, uniqueness: { scope: :material_id, message: "can only have one inventory item per material" }, if: :guest_token
  validate :must_have_one_owner

  # Allows inventory_item.name instead of material.name
  delegate :name, :rarity, :material_type, :category, :image_url, to: :material

  # Items are addressed by material in URLs, so a page works before the row exists.
  def to_param = material.snake_case_name

  private

  # The database enforces this too (inventory_items_one_owner).
  def must_have_one_owner
    return if user.present? ^ guest_token.present?

    errors.add(:base, "Inventory item must belong to either a user or a guest")
  end
end
