require "application_system_test_case"

class UserJourneyTest < ApplicationSystemTestCase
  include OauthTestHelper

  setup do
    @user = User.new(display_name: "journey")
    @user.identities.build(provider: "discord", uid: "journey-1")
    @user.save!
    @user.send(:initialize_inventory)
    mock_oauth(:discord, uid: "journey-1")
  end

  test "complete user journey: sign in, set SOL3 phase, create plan, update inventory, view optimizer results" do
    # Sign in
    with_oauth_env(:discord) do
      visit new_user_session_path
      click_button "Continue with Discord"
      assert_text "Successfully authenticated from Discord account."
      assert_text "Dashboard"
    end

    # Set SOL3 phase from Dashboard
    select "Phase 8", from: "user_sol3_phase"
    click_button "Save"
    assert_text "Your account has been updated successfully."

    # Create a plan
    visit plans_path
    assert_text "Planner"
    click_link "✚ New Plan"
    assert_text "Select Plan Type"
    click_link "Weapon"
    assert_text "Select Weapon"
    fill_in "Search by name...", with: "Kumokiri"
    click_link "Kumokiri", wait: 10
    assert_text "CONFIGURE WEAPON PLAN"
    click_button "Create Plan"
    assert_text "Plan created successfully."

    # Update inventory
    visit inventory_items_path
    assert_text "Inventory"
    click_link "Shell Credit"
    assert_text "Shell Credit"
    fill_in "inventory_item[quantity]", with: "50000"
    find("input[name='inventory_item[quantity]']").send_keys :tab
    assert_text "50k"

    # Optimizer
    visit optimizer_path
    assert_text "Waveplate Optimizer"
    click_link "> SELECT A PLAN"
    assert_text "Choose plans"
    click_button "Use all plans (1)"
    click_button "> RUN OPTIMIZER"
    assert_selector ".optimizer-metrics", wait: 10
    assert_text "Runs count what you can craft 3:1"
    assert_selector ".optimizer-material-note", text: "Shared by the whole set, crafting included", minimum: 1
  end
end
