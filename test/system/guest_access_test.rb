require "application_system_test_case"

class GuestAccessTest < ApplicationSystemTestCase
  include OauthTestHelper

  test "a guest sets a phase, enters materials, sees runs, then signs in and keeps it all" do
    credit = Material.find_by!(name: "Shell Credit")
    visit authenticated_root_path
    select "Phase 5", from: "onboarding_sol3_phase"
    click_button "Set phase"
    assert_text "1 of 3 done"

    visit plans_path
    token = page.driver.browser.cookies["guest_token"].value
    PlanForm.new(subject_type: "Resonator", subject_id: Resonator.find_by!(name: "Aalto").id).save(nil, token)

    visit inventory_quick_entry_path
    fill_in "Shell Credit", with: "1234"
    click_button "Save changes"
    assert_text "Saved 1 material."
    assert_equal [ 1234 ], Guest.new(token: token).inventory_items.where(material: credit).pluck(:quantity)

    visit optimizer_path(plan_id: Plan.find_by!(guest_token: token).id, run: 1)
    assert_text "The Farming Advisor explains these numbers"
    assert_no_selector "turbo-frame#farming-advisor"

    with_oauth_env(:discord) do
      mock_oauth(:discord, uid: "guest-system")
      visit new_user_session_path
      click_button "Continue with Discord"
      assert_selector ".user-badge"
    end
    user = Identity.find_by!(uid: "guest-system").user
    assert_equal 1, user.plans.count
    assert_equal 5, user.sol3_phase
    assert_equal 1234, user.inventory_items.find_by!(material: credit).quantity
  end
end
