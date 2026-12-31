require "test_helper"

class ApplicationControllerTest < ActionDispatch::IntegrationTest
  include OauthTestHelper

  setup do
    @user = User.new(display_name: "syncer")
    @user.identities.build(provider: "discord", uid: "app-1")
    @user.save!
    mock_oauth(:discord, uid: "app-1")
    @weapon = Weapon.find_by!(name: "Kumokiri")
  end

  test "sign in redirects to dashboard" do
    sign_in_via_oauth(:discord)

    assert_redirected_to authenticated_root_path
  end

  test "guest plans are migrated to user on sign in" do
    guest_token = SecureRandom.uuid

    guest_plan = Plan.create!(
      guest_token: guest_token,
      subject: @weapon,
      plan_data: { "input" => {}, "output" => {} }
    )

    cookies[:guest_token] = guest_token

    sign_in_via_oauth(:discord)

    guest_plan.reload
    assert_equal @user.id, guest_plan.user_id
    assert_nil guest_plan.guest_token
  end

  test "a guest's inventory and SOL3 phase move into an empty account on sign in" do
    shell = Material.find_by!(name: "Shell Credit")
    cookies[:guest_token] = "guest-sign-in"
    cookies[:guest_sol3_phase] = "5"
    Guest.new(token: "guest-sign-in").save_inventory(shell.id => 250)

    sign_in_via_oauth(:discord)

    assert_equal 250, @user.inventory_items.find_by!(material: shell).quantity
    assert_equal 5, @user.reload.sol3_phase
    assert cookies[:guest_sol3_phase].blank?
    assert_no_match(/was not used/, flash[:notice].to_s)
  end

  test "an account that has an inventory keeps it on sign in, and says so" do
    shell = Material.find_by!(name: "Shell Credit")
    @user.save_inventory(shell.id => 9)
    cookies[:guest_token] = "guest-sign-in"
    Guest.new(token: "guest-sign-in").save_inventory(shell.id => 250)

    sign_in_via_oauth(:discord)

    assert_equal 9, @user.inventory_items.find_by!(material: shell).quantity
    assert_match(/already has an inventory/, flash[:notice])
  end

  test "a failed move still signs in, says so and keeps the guest data for the next try" do
    cookies[:guest_token] = "guest-sign-in"
    Guest.new(token: "guest-sign-in").save_inventory(Material.first.id => 250)
    original = GuestDataClaim.method(:call)
    GuestDataClaim.define_singleton_method(:call) { |**| raise "claim failed" }

    sign_in_via_oauth(:discord)

    assert_redirected_to authenticated_root_path
    assert_match(/could not be moved/, flash[:alert])
    assert_equal "guest-sign-in", cookies[:guest_token]
    assert Guest.new(token: "guest-sign-in").owns_anything?
  ensure
    GuestDataClaim.define_singleton_method(:call, original)
  end

  test "a broken guest cookie never claims anything" do
    @user.save_inventory(Material.first.id => 9)
    cookies[:guest_token] = "bad token"
    assert_no_difference([ "InventoryItem.count", "Plan.count" ]) { sign_in_via_oauth(:discord) }
  end

  test "duplicate guest plan are destroyed on sign in" do
    existing_plan = Plan.create!(
      user: @user,
      subject: @weapon,
      plan_data: { "input" => {}, "output" => {} }
    )

    guest_token = SecureRandom.uuid

    duplicate_guest_plan = Plan.create!(
      guest_token: guest_token,
      subject: @weapon,
      plan_data: { "input" => {}, "output" => {} }
    )

    cookies[:guest_token] = guest_token

    assert_difference "Plan.count", -1 do
      sign_in_via_oauth(:discord)
    end

    assert_raises(ActiveRecord::RecordNotFound) { duplicate_guest_plan.reload }
    assert_nothing_raised { existing_plan.reload }
  end

  test "guest token cookie is cleared after sign in" do
    guest_token = SecureRandom.uuid

    Plan.create!(
      guest_token: guest_token,
      subject: @weapon,
      plan_data: { "input" => {}, "output" => {} }
    )

    cookies[:guest_token] = guest_token

    sign_in_via_oauth(:discord)

    assert cookies[:guest_token].blank?
  end

  test "sign in without guest token does not affect plans" do
    Plan.create!(
      user: @user,
      subject: @weapon,
      plan_data: { "input" => {}, "output" => {} }
    )

    assert_no_difference "Plan.count" do
      sign_in_via_oauth(:discord)
    end
  end

  test "sign out redirects to root" do
    sign_in @user
    delete destroy_user_session_path
    assert_redirected_to root_path
  end
end
