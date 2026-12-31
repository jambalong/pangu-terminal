require "application_system_test_case"

class LevelUpTest < ApplicationSystemTestCase
  setup do
    @user = User.create!(email: "levelup-system@example.com", password: "password123", sol3_phase: 3)
    PlanForm.new(subject_type: "Resonator", subject_id: Resonator.find_by!(name: "Aalto").id).save(@user, nil)
    @credit = Material.find_by!(name: "Shell Credit")
    @user.inventory_item_for(@credit).update!(quantity: 1_000_000)
  end

  test "level up a plan: enter levels, go back, preview and confirm" do
    sign_in_as(@user)
    visit plans_path
    click_link "Level up"
    assert_text "Enter what you reached in the game"
    assert_no_axe_violations

    fill_in "Level", with: "40"
    click_button "Preview"
    assert_text "At rank 0 the highest level is 20"
    wait_for_animations

    fill_in "Ascension Rank", with: "1"
    click_button "Preview"
    assert_text "What changes in your inventory"
    assert_text "1,000,000"
    assert_no_axe_violations

    click_link "Back"
    assert_field "Level", with: "40"
    wait_for_animations
    click_button "Preview"
    assert_button "Confirm"
    wait_for_animations
    click_button "Confirm"

    assert_text "Updated Aalto. Inventory updated."
    assert_no_selector "[role=dialog]"
    assert_operator @user.inventory_item_for(@credit).reload.quantity, :<, 1_000_000
    assert_equal 40, @user.plans.reload.first.plan_data["input"]["current_level"]
  end
end
