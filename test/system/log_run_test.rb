require "application_system_test_case"

class LogRunTest < ApplicationSystemTestCase
  test "a guest logs a run from the optimizer, corrects a number and sees new results" do
    drip = Material.find_by!(name: "Inert Metallic Drip")
    visit authenticated_root_path
    select "Phase 7", from: "onboarding_sol3_phase"
    click_button "Set phase"
    assert_text "1 of 3 done"

    visit plans_path
    token = page.driver.browser.cookies["guest_token"].value
    plan = Plan.create!(guest_token: token, subject: Weapon.find_by!(name: "Kumokiri"),
                        plan_data: { "input" => {}, "output" => { drip.id.to_s => 30 } })

    visit optimizer_path(plan_id: plan.id, run: 1)
    assert_text "-30"
    select_option = find("#log_run_place option", text: "Garden of Salvation")
    select_option.select_option
    fill_in "log_run_runs", with: "3"
    click_button "See average drops"
    assert_text "Real drops vary"
    assert_no_axe_violations

    fill_in "Inert Metallic Drip", with: "25"
    wait_for_animations
    click_button "Add 3 runs to inventory"

    assert_text "Added the drops from 3 runs of Garden of Salvation to your inventory."
    assert_no_selector "[role=dialog]"
    assert_text "-5"
    assert_equal 25, InventoryItem.find_by!(guest_token: token, material: drip).quantity
  end
end
