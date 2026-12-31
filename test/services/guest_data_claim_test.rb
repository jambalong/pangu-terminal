require "test_helper"

class GuestDataClaimTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "claim@example.com", password: "password123")
    @material = Material.find_by!(name: "Shell Credit")
    @guest = Guest.new(token: "guest-claim", sol3_phase: "4")
  end

  def claim = GuestDataClaim.call(user: @user, guest: @guest)

  test "an empty account gets the guest's numbers and phase" do
    @user.inventory_item_for(@material) # a row at 0 is still empty
    @guest.save_inventory(@material.id => 500)

    assert_equal({ inventory: :moved }, claim)
    assert_equal 500, @user.inventory_items.find_by!(material: @material).quantity
    assert_equal 4, @user.reload.sol3_phase
    assert_empty @guest.inventory_items
  end

  test "an account with an inventory and a phase keeps its own" do
    @user.update!(sol3_phase: 7)
    @user.save_inventory(@material.id => 9)
    @guest.save_inventory(@material.id => 500, Material.find_by!(name: "Cadence Seed").id => 3)

    assert_equal({ inventory: :kept_account }, claim)
    assert_equal [ 9 ], @user.inventory_items.where("quantity > 0").pluck(:quantity)
    assert_equal 7, @user.reload.sol3_phase
    assert_empty @guest.inventory_items
  end

  test "plans move, except a subject the account already plans" do
    data = { "input" => {}, "output" => {} }
    first, second = Weapon.order(:id).first(2)
    own = Plan.create!(user: @user, subject: first, plan_data: data)
    [ first, second ].each { |weapon| Plan.create!(guest_token: @guest.token, subject: weapon, plan_data: data) }

    assert_equal({ inventory: :none }, claim)
    assert_equal [ first, second ], @user.plans.map(&:subject).sort_by(&:id)
    assert Plan.exists?(own.id)
    assert_empty @guest.plans
  end

  test "two guest plans for one subject (saved at the same instant) leave one plan" do
    2.times do
      Plan.new(guest_token: @guest.token, subject: Weapon.first, plan_data: { "input" => {}, "output" => {} }).save!(validate: false)
    end

    claim
    assert_equal 1, @user.plans.count
    assert_empty @guest.plans
  end
end
