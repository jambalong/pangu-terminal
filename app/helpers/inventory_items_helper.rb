module InventoryItemsHelper
  # Built from the material: a card can stand for a row that is not saved yet.
  def inventory_card_id(item) = "inventory_item_material_#{item.material_id}"

  def inventory_card_classes(reconciliation)
    classes = [ "group" ]
    classes << "can-synthesize" if reconciliation&.dig(:craftable_count)
    classes << "used-higher-rarity" if reconciliation&.dig(:used_higher_rarity)
    classes.join(" ")
  end
end
