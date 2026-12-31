require "test_helper"

class PlanLevelUpsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "levelups@example.com", password: "password123")
    @weapon = Weapon.find_by!(name: "Kumokiri")
    @plan = PlanForm.new(subject_type: "Weapon", subject_id: @weapon.id).save(@user, nil)
    @credit = Material.find_by!(name: "Shell Credit")
    @user.inventory_item_for(@credit).update!(quantity: 9_000_000)
    sign_in @user
  end

  def preview_token(plan, levels)
    get plan_level_up_path(plan, level_up: levels)
    assert_response :ok
    css_select("input[name=token]").first["value"]
  end

  test "someone else's plan is a 404 and stays unchanged" do
    stranger = User.create!(email: "levelups_stranger@example.com", password: "password123")
    theirs = PlanForm.new(subject_type: "Weapon", subject_id: @weapon.id).save(stranger, nil)

    get plan_level_up_path(theirs)
    assert_response :not_found
    post plan_level_up_path(theirs), params: { level_up: { level: 20 }, token: "x" }
    assert_response :not_found
    assert_equal 1, theirs.reload.plan_data["input"]["current_level"]
  end

  def assert_gone_dialog
    assert_response :not_found
    assert_select "[role=dialog] h2", text: "This plan is not in your planner"
    assert_select "[role=dialog] [role=alert]", text: /Nothing was changed just now/
    assert_select "a[href=?][data-turbo-frame=_top]", plans_path, text: "Reload the planner"
  end

  def dialog_text = css_select("[role=dialog]").text.squish

  test "a deleted plan explains itself, for the form and the confirm" do
    @plan.destroy!

    get plan_level_up_path(@plan)
    assert_gone_dialog
    post plan_level_up_path(@plan), params: { level_up: { level: 20 }, token: "x" }
    assert_gone_dialog
  end

  test "a deleted plan inside the modal frame has no layout" do
    @plan.destroy!

    get plan_level_up_path(@plan), headers: { "Turbo-Frame" => "modal" }

    assert_gone_dialog
    assert_select "turbo-frame#modal"
    assert_select "nav", count: 0
  end

  test "another person's plan answers exactly like a deleted one" do
    stranger = User.create!(email: "levelups_other@example.com", password: "password123")
    theirs = PlanForm.new(subject_type: "Weapon", subject_id: @weapon.id).save(stranger, nil)
    deleted_id = @plan.id
    @plan.destroy!

    [ ->(id) { get plan_level_up_path(id) }, ->(id) { post plan_level_up_path(id), params: { token: "x" } } ].each do |request|
      request.call(deleted_id)
      deleted = [ response.status, dialog_text ]
      request.call(theirs.id)

      assert_equal deleted, [ response.status, dialog_text ]
      assert_gone_dialog
    end
    assert_equal 1, theirs.reload.plan_data["input"]["current_level"]
  end

  test "finishing a plan twice answers with the dialog and spends once" do
    targets = { level: 90, ascension_rank: 6 }
    token = preview_token(@plan, targets)
    post plan_level_up_path(@plan), params: { level_up: targets, token: token }
    left = @user.inventory_items.order(:material_id).pluck(:material_id, :quantity)

    post plan_level_up_path(@plan), params: { level_up: targets, token: token }

    assert_gone_dialog
    assert_equal left, @user.inventory_items.order(:material_id).pluck(:material_id, :quantity)
  end

  test "a plan deleted between the lookup and the lock gets the same dialog" do
    original = PlanLevelUp.instance_method(:apply!)
    PlanLevelUp.define_method(:apply!) { |_token| raise ActiveRecord::RecordNotFound }

    post plan_level_up_path(@plan), params: { level_up: { level: 20 }, token: "x" }

    assert_gone_dialog
  ensure
    PlanLevelUp.define_method(:apply!, original)
  end

  test "the planner links to the form" do
    get plans_path
    assert_select "a[href=?][aria-label=?]", plan_level_up_path(@plan), "Level up Kumokiri"

    get plan_level_up_path(@plan)
    assert_response :ok
    assert_select "[role=dialog] h2", text: "Level up Kumokiri"
    assert_select "label[for=level_up_level]"
    assert_select "input[name='level_up[level]'][min='1'][max='90']"
  end

  test "the preview shows before and after and saves nothing" do
    get plan_level_up_path(@plan, level_up: { level: 20 })

    assert_response :ok
    assert_select "table th", text: /Shell Credit/
    assert_select "td", text: "9,000,000"
    assert_select "input[type=submit][value=Confirm]"
    assert_equal 9_000_000, @user.inventory_item_for(@credit).quantity
    assert_equal 1, @plan.reload.plan_data["input"]["current_level"]
  end

  test "bad levels go back to the form with a message" do
    get plan_level_up_path(@plan, level_up: { level: 60 })

    assert_response :unprocessable_content
    assert_select "[role=alert]", text: /highest level is 20/
    assert_select "input[name='level_up[level]'][value='60']"
  end

  test "odd parameters do not raise" do
    get plan_level_up_path(@plan, level_up: "x")
    assert_response :ok
    get plan_level_up_path(@plan, level_up: { level: { a: 1 } })
    assert_response :ok
    post plan_level_up_path(@plan), params: { token: { a: 1 }, level_up: { level: 20 } }
    assert_response :unprocessable_content
  end

  test "confirming updates the plan, the inventory and the page" do
    token = preview_token(@plan, { level: 20 })
    post plan_level_up_path(@plan), params: { level_up: { level: 20 }, token: token }, as: :turbo_stream

    assert_response :ok
    assert_match "Updated Kumokiri and your inventory.", response.body
    assert_equal 20, @plan.reload.plan_data["input"]["current_level"]
    assert_operator @user.inventory_item_for(@credit).quantity, :<, 9_000_000
  end

  test "a second submit is refused with a fresh dialog" do
    token = preview_token(@plan, { level: 20 })
    2.times { post plan_level_up_path(@plan), params: { level_up: { level: 20 }, token: token } }

    assert_response :unprocessable_content
    assert_select "[role=alert]", text: /this confirm was not applied/
    assert_select "[role=alert]", text: /Choose at least one/, count: 0
  end

  test "finishing the plan says so first, then removes it" do
    @plan.share!
    targets = { level: 90, ascension_rank: 6 }
    token = preview_token(@plan, targets)
    assert_select ".level-up-finished", text: /will be removed.*shared link stops working/m
    assert_select "input[type=submit][value='Confirm and remove plan']"

    post plan_level_up_path(@plan), params: { level_up: targets, token: token }
    assert_redirected_to plans_path
    assert_not Plan.exists?(@plan.id)
  end

  test "guests move their plan and spend their own inventory" do
    sign_out @user
    get plans_path
    guest = PlanForm.new(subject_type: "Weapon", subject_id: @weapon.id).save(nil, cookies[:guest_token])
    owner = Guest.new(token: cookies[:guest_token])
    owner.save_inventory(@credit.id => 9_000_000)
    token = preview_token(guest, { level: 20 })
    assert_select "th", text: "Have", count: 1

    post plan_level_up_path(guest), params: { level_up: { level: 20 }, token: token }
    assert_redirected_to plans_path
    assert_equal 20, guest.reload.plan_data["input"]["current_level"]
    assert_operator owner.inventory_items.find_by!(material: @credit).quantity, :<, 9_000_000
  end
end
