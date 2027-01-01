require "application_system_test_case"

class FinishSoonerSystemTest < ApplicationSystemTestCase
  test "a guest sees ways to finish sooner and can go on to the Planner" do
    visit authenticated_root_path
    select "Phase 5", from: "onboarding_sol3_phase"
    click_button "Set phase"
    assert_text "1 of 3 done"

    visit plans_path
    token = page.driver.browser.cookies["guest_token"].value
    PlanForm.new(subject_type: "Resonator", subject_id: Resonator.find_by!(name: "Aalto").id).save(nil, token)

    visit optimizer_path(plan_id: Plan.find_by!(guest_token: token).id, run: 1)
    within "turbo-frame#finish-sooner" do
      assert_text "WAYS_TO_FINISH_SOONER"
      assert_text "Aalto: stay at level 80 instead of 90"
    end
    assert_no_axe_violations

    # Loaded again at phone width, with the panel on screen.
    page.current_window.resize_to(375, 800)
    page.refresh
    assert_selector "turbo-frame#finish-sooner .finish-sooner-item", visible: true
    assert_not page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

    within("turbo-frame#finish-sooner") { click_link "Planner" }
    assert_selector "h1", text: "Planner"
    assert_current_path plans_path
  end
end
