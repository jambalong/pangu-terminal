# What a User and a Guest share: an inventory keyed by material. Includers define
# `inventory_items` and `inventory_key` (the column and value that mark a row as theirs).
module InventoryOwner
  # Creates or overwrites quantities: { material_id => quantity }.
  # Rows are always locked and written in material order, so two saves at the same
  # moment wait for each other instead of deadlocking.
  def save_inventory(quantities)
    return if quantities.empty?

    InventoryItem.upsert_all(inventory_rows(quantities), unique_by: inventory_unique_by)
  end

  # Current quantities, { material_id => quantity }, held until the transaction ends.
  # A missing row is created at 0, because a row that does not exist cannot be locked.
  def lock_inventory(material_ids)
    return {} if material_ids.empty?

    InventoryItem.upsert_all(
      inventory_rows(material_ids.index_with(0)),
      unique_by: inventory_unique_by,
      on_duplicate: Arel.sql("quantity = inventory_items.quantity"),
      returning: %w[material_id quantity]
    ).rows.to_h
  end

  # The same for every row there is. Creates none, so it cannot hold a row that a
  # save is still adding; use lock_inventory where that matters.
  def lock_whole_inventory
    inventory_items.reorder(:material_id).lock.pluck(:material_id, :quantity).to_h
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

  private

  def inventory_unique_by = [ inventory_key.keys.first, :material_id ]

  def inventory_rows(quantities)
    quantities.sort.map { |material_id, quantity| inventory_key.merge(material_id: material_id, quantity: quantity) }
  end
end
