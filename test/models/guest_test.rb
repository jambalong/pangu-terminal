require "test_helper"

class GuestTest < ActiveSupport::TestCase
  setup do
    @material = Material.find_by!(name: "Shell Credit")
    @guest = Guest.new(token: "guest-model")
  end

  test "refuses a token that could match other people's rows" do
    [ nil, "", "short", "has space in it", "x" * 65, [ "guest-model" ] ].each do |token|
      assert_raises(ArgumentError) { Guest.new(token: token) }
    end
  end

  test "keeps only a real SOL3 phase" do
    assert_equal 5, Guest.new(token: "guest-model", sol3_phase: "5").sol3_phase
    [ nil, "", "0", "9", "5x" ].each { |phase| assert_nil Guest.new(token: "guest-model", sol3_phase: phase).sol3_phase }
  end

  test "saving twice keeps one row per material" do
    2.times { |i| @guest.save_inventory(@material.id => i + 1) }

    assert_equal [ 2 ], @guest.inventory_items.pluck(:quantity)
    assert_equal Material.count, @guest.full_inventory.size
    assert @guest.owns_anything?
    assert_not Guest.new(token: "other-guest").owns_anything?
  end

  test "an inventory row belongs to an account or a guest, never both or neither" do
    user = User.create!(email: "guest-model@example.com", password: "password123")
    [ {}, { user: user, guest_token: "guest-model" } ].each do |owner|
      item = InventoryItem.new(material: @material, quantity: 1, **owner)
      assert_not item.valid?
      assert_raises(ActiveRecord::StatementInvalid) { InventoryItem.transaction(requires_new: true) { item.save!(validate: false) } }
    end
  end
end
