# Guests (no account) can keep an inventory under the same random cookie token
# their plans use. Every row belongs to exactly one owner: a user or a guest.
# Existing rows all have a user and are not changed.
#
# Rolling back needs the guest rows deleted first: DELETE FROM inventory_items WHERE user_id IS NULL.
class AllowGuestInventoryItems < ActiveRecord::Migration[8.1]
  def change
    change_column_null :inventory_items, :user_id, true
    add_column :inventory_items, :guest_token, :string
    add_index :inventory_items, [ :guest_token, :material_id ], unique: true
    add_check_constraint :inventory_items, "num_nonnulls(user_id, guest_token) = 1", name: "inventory_items_one_owner"
  end
end
