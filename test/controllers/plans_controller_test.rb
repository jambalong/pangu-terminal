require "test_helper"

class PlansControllerIndexTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "plans_index@example.com", password: "password123")
  end

  test "authenticated user can access index" do
    sign_in @user
    get plans_path
    assert_response :ok
  end

  test "guest can access index" do
    get plans_path
    assert_response :ok
  end

  test "index shows the empty state and a create button when there are no plans" do
    sign_in @user
    get plans_path

    assert_select ".plans-empty .new-plan-btn"
  end

  test "guests are told no account is needed" do
    get plans_path

    assert_select ".plans-empty-note", text: /No account is needed/
  end

  test "signed-in users are not told to sign in" do
    sign_in @user
    get plans_path

    assert_select ".plans-empty-note", count: 0
  end
end

class PlansControllerNewTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "plans_new@example.com", password: "password123")
    sign_in @user
  end

  test "step 1 renders successfully" do
    get new_plan_path(step: 1)
    assert_response :ok
  end

  test "step 2 loads subjects list for valid subject type" do
    get new_plan_path(step: 2, subject_type: "Weapon")
    assert_response :ok
  end

  test "step 2 renders successfully with existing plans" do
    weapon = Weapon.find_by!(name: "Kumokiri")
    Plan.create!(
      user: @user,
      subject: weapon,
      plan_data: { "input" => {}, "output" => {} }
    )

    get new_plan_path(step: 2, subject_type: "Weapon")

    assert_response :ok
  end

  test "step 3 loads subject and builds form" do
    weapon = Weapon.find_by!(name: "Kumokiri")
    get new_plan_path(step: 3, subject_type: "Weapon", subject_id: weapon.id)
    assert_response :ok
  end

  test "invalid subject type renders successfully with errors" do
    get new_plan_path(step: 2, subject_type: "Character"),
      headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :ok
  end
end

class PlansControllerCreateTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "plans_create@example.com", password: "password123")
    @weapon = Weapon.find_by!(name: "Kumokiri")
  end

  test "creates plan and redirects on HTML success" do
    sign_in @user

    assert_difference "Plan.count", 1 do
      post plans_path, params: { plan: weapon_params }
    end

    assert_redirected_to plans_path
  end

  test "creates plan and returns turbo stream success on success" do
    sign_in @user

    assert_difference "Plan.count", 1 do
      post plans_path,
        params: { plan: weapon_params },
        headers: { "Accept" => "text/vnd.turbo-stream.html" }
    end

    assert_response :ok
  end

  test "guest can create a plan" do
    assert_difference "Plan.count", 1 do
      post plans_path, params: { plan: weapon_params }
    end

    assert_redirected_to plans_path
  end

  test "renders error when subject is missing" do
    sign_in @user

    assert_no_difference "Plan.count" do
      post plans_path,
        params: { plan: weapon_params.merge(subject_id: 0) },
        headers: { "Accept" => "text/vnd.turbo-stream.html" }
    end

    assert_response :ok
  end

  test "plain HTML create with invalid levels redirects back with the errors instead of 406" do
    sign_in @user

    assert_no_difference "Plan.count" do
      post plans_path, params: { plan: weapon_params.merge(current_level: 30, target_level: 20) }
    end

    assert_redirected_to plans_path
    assert flash[:alert].present?
  end

  test "plain HTML create with a missing subject redirects back instead of 406" do
    sign_in @user

    assert_no_difference "Plan.count" do
      post plans_path, params: { plan: weapon_params.merge(subject_id: 0) }
    end

    assert_redirected_to plans_path
    assert flash[:alert].present?
  end

  test "renders errors on duplicate path" do
    sign_in @user
    Plan.create!(
      user: @user,
      subject: @weapon,
      plan_data: { "input" => {}, "output" => {} }
    )

    assert_no_difference "Plan.count" do
      post plans_path,
        params: { plan: weapon_params },
        headers: { "Accept" => "text/vnd.turbo-stream.html" }
    end

    assert_response :ok
  end

  test "renders error on planner validation error" do
    sign_in @user

    assert_no_difference "Plan.count" do
      post plans_path,
        params: { plan: weapon_params.merge(current_level: 90, target_level: 1) },
        headers: { "Accept" => "text/vnd.turbo-stream.html" }
    end

    assert_response :ok
  end

  private

  def weapon_params
    {
      subject_type: "Weapon",
      subject_id: @weapon.id,
      current_level: 1,
      target_level: 20,
      current_ascension_rank: 0,
      target_ascension_rank: 1
    }
  end
end

class PlansControllerEditTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "plans_edit@example.com", password: "password123")
    @other_user = User.create!(email: "plans_edit_other@example.com", password: "password123")
    @weapon = Weapon.find_by!(name: "Kumokiri")
    @plan = Plan.create!(
      user: @user,
      subject: @weapon,
      plan_data: {
        "input" => {
          "current_level" => 1, "target_level" => 20,
          "current_ascension_rank" => 0, "target_ascension_rank" => 1
        },
        "output" => {}
      }
    )
  end

  test "owner can access edit" do
    sign_in @user
    get edit_plan_path(@plan)

    assert_response :ok
  end

  test "non-owner gets 404" do
    sign_in @other_user
    get edit_plan_path(@plan)

    assert_response :not_found
  end
end

class PlansControllerUpdateTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "plans_update@example.com", password: "password123")
    @other_user = User.create!(email: "plans_update_other@example.com", password: "password123")
    @weapon = Weapon.find_by!(name: "Kumokiri")
    @plan = Plan.create!(
      user: @user,
      subject: @weapon,
      plan_data: {
        "input" => {
          "current_level" => 1, "target_level" => 20,
          "current_ascension_rank" => 0, "target_ascension_rank" => 1
        },
        "output" => {}
      }
    )
  end

  test "owner can update plan and is redirected" do
    sign_in @user
    patch plan_path(@plan), params: { plan: update_params }

    assert_redirected_to plans_path
  end

  test "owner can update plan via turbo stream" do
    sign_in @user
    patch plan_path(@plan),
      params: { plan: update_params },
      headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_response :ok
  end

  test "non-owner gets 404" do
    sign_in @other_user
    patch plan_path(@plan), params: { plan: update_params }

    assert_response :not_found
  end

  test "an update keeps the plan's own subject whatever is sent" do
    sign_in @user
    [ "Resonator", "User", "Kernel", "", "Nope" ].each do |type|
      patch plan_path(@plan), params: { plan: update_params.merge(subject_type: type, subject_id: @user.id) }

      assert_redirected_to plans_path
      assert_equal @weapon, @plan.reload.subject
    end
  end

  test "renders error on validation error" do
    sign_in @user
    original_plan_data = @plan.plan_data

    patch plan_path(@plan),
      params: { plan: update_params.merge(current_level: 90, target_level: 1) },
      headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_equal original_plan_data, @plan.reload.plan_data
  end

  private

  def update_params
    {
      subject_type: "Weapon",
      subject_id: @weapon.id,
      current_level: 1,
      target_level: 40,
      current_ascension_rank: 0,
      target_ascension_rank: 2
    }
  end
end

class PlansControllerDestroyTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "plans_destroy@example.com", password: "password123")
    @other_user = User.create!(email: "plans_destroy_other@example.com", password: "password123")
    @weapon = Weapon.find_by!(name: "Kumokiri")
    @plan = Plan.create!(
      user: @user,
      subject: @weapon,
      plan_data: { "input" => {}, "output" => {} }
    )
  end


  test "owner can delete plan and is redirected" do
    sign_in @user

    assert_difference "Plan.count", -1 do
      delete plan_path(@plan)
    end

    assert_redirected_to plans_path
  end

  test "owner can delete plan via turbo streams" do
    sign_in @user

    assert_difference "Plan.count", -1 do
      delete plan_path(@plan),
        headers: { "Accept" => "text/vnd.turbo-stream.html" }
    end

    assert_response :ok
  end

  test "non-owner gets 404" do
    sign_in @other_user

    assert_no_difference "Plan.count" do
      delete plan_path(@plan)
    end

    assert_response :not_found
  end

  test "confirm_delete renders for owner" do
    sign_in @user
    get confirm_delete_plan_path(@plan)
    assert_response :ok
  end

  test "confirm_delete returns 404 for non-owner" do
    sign_in @other_user
    get confirm_delete_plan_path(@plan)
    assert_response :not_found
  end
end

class PlansControllerResponseTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html" }.freeze

  setup do
    @user = User.create!(email: "plans_response@example.com", password: "password123")
    @weapon = Weapon.find_by!(name: "Kumokiri")
    sign_in @user
  end

  test "create, update and delete refresh the message, totals and list and close the dialog" do
    post plans_path, params: { plan: levels }, headers: STREAM
    assert_refreshed "Plan created successfully.", cards: 1

    patch plan_path(@user.plans.first), params: { plan: levels(target_level: 40) }, headers: STREAM
    assert_refreshed "Plan updated successfully.", cards: 1

    delete plan_path(@user.plans.first), headers: STREAM
    assert_refreshed "Plan deleted successfully.", cards: 0
  end

  test "without JavaScript the next page shows the same messages" do
    post plans_path, params: { plan: levels }
    assert_equal "Plan created successfully.", flash[:notice]

    patch plan_path(@user.plans.first), params: { plan: levels(target_level: 40) }
    assert_equal "Plan updated successfully.", flash[:notice]

    delete plan_path(@user.plans.first)
    assert_equal "Plan deleted successfully.", flash[:notice]
  end

  test "a form that cannot be saved comes back in the dialog with its errors and what was typed" do
    plan = PlanForm.new(levels).save(@user, nil)
    [ [ :post, plans_path, levels(subject_id: Weapon.where.not(id: @weapon.id).first.id) ], [ :patch, plan_path(plan), levels ] ].each do |verb, path, form|
      send(verb, path, params: { plan: form.merge(current_level: 30, target_level: 20) }, headers: STREAM)

      assert_response :ok
      assert_select "turbo-stream", count: 1
      assert_select "turbo-stream[action=update][target=plan-form-frame]" do
        assert_select ".error-list li", minimum: 1
        assert_select "input[name='plan[current_level]'][value='30']"
      end
    end
  end

  test "an unknown subject type or subject is refused in words" do
    { { subject_type: "User" } => "Invalid subject class", { subject_id: 0 } => "The selected Weapon could not be found." }.each do |bad, message|
      post plans_path, params: { plan: levels(**bad) }, headers: STREAM
      assert_select ".error-list li", text: message

      post plans_path, params: { plan: levels(**bad) }
      assert_equal message, flash[:alert]
    end

    [ 2, 3 ].each do |step|
      get new_plan_path(step: step, subject_type: "User")
      assert_redirected_to plans_path
      assert_equal "Invalid subject class", flash[:alert]
    end
  end

  private

  def assert_refreshed(message, cards:)
    assert_response :ok
    assert_select "turbo-stream[target=flash-container] .flash-message.notice", text: /#{message}/
    assert_select "turbo-stream[target=materials-summary-content]", count: 1
    assert_select "turbo-stream[target=plans-list] .plan-card", count: cards
    assert_select "turbo-stream[action=replace][target=modal] turbo-frame#modal:empty"
  end

  def levels(**changes)
    { subject_type: "Weapon", subject_id: @weapon.id, current_level: 1, target_level: 20, current_ascension_rank: 0, target_ascension_rank: 1 }.merge(changes)
  end
end
