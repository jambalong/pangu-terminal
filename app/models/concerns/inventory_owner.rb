# What a User and a Guest share: an inventory keyed by material. Includers define
# `inventory_items` and `inventory_key` (the column and value that mark a row as theirs).
module InventoryOwner
  # Creates or overwrites quantities: { material_id => quantity }.
  def save_inventory(quantities)
    return if quantities.empty?

    InventoryItem.upsert_all(
      quantities.map { |material_id, quantity| inventory_key.merge(material_id: material_id, quantity: quantity) },
      unique_by: [ inventory_key.keys.first, :material_id ]
    )
  end

  # The row for a material, new (and unsaved) when nothing was entered yet.
  def inventory_item_or_new(material)
    inventory_items.find_by(material_id: material.id) || InventoryItem.new(inventory_key.merge(material: material))
  end

  # One item per material, including materials nothing was entered for.
  def full_inventory
    items = inventory_items.includes(:material).index_by(&:material_id)
    Material.order(:id).map { |material| items[material.id] || InventoryItem.new(inventory_key.merge(material: material)) }
  end

  def owns_anything?
    inventory_items.where("quantity > 0").exists?
  end
end
