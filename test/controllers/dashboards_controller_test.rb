class DashboardsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "dashboard@example.com", password: "password123")
  end

  test "a guest gets the dashboard, without account links" do
    get authenticated_root_path

    assert_response :ok
    assert_select ".onboarding-card"
    assert_select "form[action='#{guest_sol3_phase_path}'] select#user_sol3_phase"
    assert_select "a[href='#{edit_user_registration_path}']", count: 0
  end

  test "returns 200 for authenticated user" do
    sign_in @user
    get authenticated_root_path
    assert_response :ok
  end

  test "a new account sees the getting started checklist" do
    sign_in @user
    get authenticated_root_path

    assert_select ".onboarding-card"
    assert_select ".onboarding-step", count: 3
    assert_select ".onboarding-step.is-done", count: 0
  end

  test "finished steps are marked and the card goes away when all are done" do
    @user.update!(sol3_phase: 3)
    sign_in @user
    get authenticated_root_path
    assert_select ".onboarding-step.is-done", count: 1

    Plan.create!(user: @user, subject: Weapon.find_by!(name: "Kumokiri"), plan_data: { "input" => {}, "output" => {} })
    @user.inventory_item_for(Material.find_by!(name: "Shell Credit")).update!(quantity: 1)
    get authenticated_root_path
    assert_select ".onboarding-card", count: 0
  end

  test "page has no duplicate element ids" do
    sign_in @user
    get authenticated_root_path

    ids = css_select("[id]").map { |node| node["id"] }
    assert_equal [], ids.tally.select { |_id, count| count > 1 }.keys
  end
end

class DashboardsControllerPlansTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "dashboard_plans@example.com", password: "password123")
    @weapon = Weapon.find_by!(name: "Kumokiri")
    sign_in @user
  end

  test "the dashboard shows the two newest plans with their materials" do
    plans = Weapon.order(:id).first(3).map.with_index { |weapon, i| travel(i.minutes) { PlanForm.new(levels(subject_id: weapon.id)).save(@user, nil) } }
    get authenticated_root_path

    assert_equal plans.last(2).reverse.map { |plan| "plan_#{plan.id}" }, css_select(".plan-card").map { |card| card["id"] }
    assert_select "#plan_#{plans.last.id} .material-grid-item", count: plans.last.plan_data["output"].size
  end

  private

  def levels(**changes)
    { subject_type: "Weapon", subject_id: @weapon.id, current_level: 1, target_level: 20, current_ascension_rank: 0, target_ascension_rank: 1 }.merge(changes)
  end
end
