require "test_helper"

class OptimizersControllerIndexTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "optimizer@example.com", password: "password123", sol3_phase: 3)
    @weapon = Weapon.find_by!(name: "Kumokiri")
    @shell_credit = Material.find_by!(name: "Shell Credit")
    @basic_energy_core = Material.find_by!(name: "Basic Energy Core")
    @lf_whisperin_core = Material.find_by!(name: "LF Whisperin Core")

    @plan = Plan.create!(
      user: @user,
      subject: @weapon,
      plan_data: {
        "input" => {
          "current_level" => 1, "target_level" => 20,
          "current_ascension_rank" => 0, "target_ascension_rank" => 1
        },
        "output" => {
          @shell_credit.id => 25480,
          @basic_energy_core.id => 38,
          @lf_whisperin_core.id => 6
        }
      }
    )
  end

  test "a guest gets runs for their own plan, and a sign-in note instead of the advisor" do
    cookies[:guest_token] = "guest-optimizer"
    cookies[:guest_sol3_phase] = "3"
    @plan.update!(user: nil, guest_token: "guest-optimizer")
    get optimizer_path, params: { plan_id: @plan.id, run: 1 }

    assert_response :ok
    assert_select ".optimizer-results-title"
    assert_select "turbo-frame#farming-advisor", count: 0
    assert_select ".optimizer-hint a[href='#{new_user_session_path}']", text: "Sign in"
  end

  test "a guest cannot open an account's plan" do
    get optimizer_path, params: { plan_id: @plan.id, run: 1 }

    assert_select ".optimizer-results-title", count: 0
  end

  test "authenticated user can access optimizer" do
    sign_in @user
    get optimizer_path
    assert_response :ok
  end

  test "the run log lists each place once, with runs left first and each simulation reward" do
    sign_in @user
    get optimizer_path(plan_id: @plan.id, run: 1)

    options = css_select("#log_run_place option")
    keys = options.map { |option| option["value"] }
    labels = options.map(&:text)
    assert_equal keys.uniq, keys
    assert_equal labels.partition { |label| label.include?("left)") }.flatten, labels
    assert labels.any? { |label| label.start_with?("Simulation Training: Shell Credit") }, labels.inspect
    assert_select "section[aria-labelledby=log-run-title] input#log_run_runs[value='1'][max='50']"
  end

  test "a plan the inventory covers says there is nothing to farm, only after running" do
    sign_in @user
    @user.save_inventory(@plan.plan_data["output"].transform_keys(&:to_i))

    get optimizer_path(plan_id: @plan.id)
    assert_select ".optimizer-hint", text: /everything these plans need/, count: 0

    get optimizer_path(run: 1)
    assert_select "turbo-frame#optimizer-results .optimizer-hint", text: /everything these plans need/
    assert_select ".optimizer-hint a[href=?]", plans_path, text: "Planner"
    assert_select "section.log-run", count: 0
  end

  test "loads plan from plan_id param and stores in session" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }

    assert_response :ok
    assert_equal [ @plan.id.to_s ], session[:optimizer_plan_ids]
  end

  test "labels quest rewards apart from open-world materials" do
    code = Material.find_by!(name: "Mysterious Code")
    @plan.update!(plan_data: @plan.plan_data.merge("output" => { code.id => 5, @lf_whisperin_core.id => 6 }))
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id, run: 1 }

    labels = css_select(".optimizer-source-chip--empty").map { |chip| chip.text.strip }
    assert_equal [ "No Waveplate source", "Open-world only" ], labels.sort
  end

  test "says when a material only drops at a higher SOL3 phase" do
    storm = Material.find_by!(name: "Storm-Etched Stone")
    @user.update!(sol3_phase: 2)
    @plan.update!(plan_data: @plan.plan_data.merge("output" => { storm.id => 5 }))
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id, run: 1 }

    assert_select ".optimizer-source-chip--empty", text: "Not at your SOL3 phase yet"
    assert_select ".optimizer-locked", text: /1 material you still need does not drop at SOL3 phase 2 yet/
    assert_select ".optimizer-metric-value", text: "Nothing to farm"
    assert_select ".optimizer-metric-value", text: "Ready now", count: 0
  end

  test "cards say what the runs include and what other runs cover" do
    @user.update!(sol3_phase: 7)
    needs = { "Storm-Etched Stone" => 1, "Rage Tacet Core" => 46, "Shell Credit" => 50_000 }
    @plan.update!(plan_data: { "input" => {}, "output" => needs.to_h { |name, quantity| [ Material.find_by!(name: name).id, quantity ] } })
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id, run: 1 }

    cards = css_select(".optimizer-material-card").to_h do |card|
      [ card.at_css(".optimizer-material-name").text, card.text.squish ]
    end
    assert_match(/Shared by the whole set, crafting included/, cards["Storm-Etched Stone"])
    # 46 / 4.28 = 11 runs, 9,600 Shell Credit each
    assert_match(/11 runs .* Also gives about 105,600 Shell Credit, 39 Advanced Resonance Potion, and 39 Advanced Energy Core/, cards["Rage Tacet Core"])
    assert_match(/No extra runs Your other runs give about/, cards["Shell Credit"])
    assert_select ".optimizer-locked", count: 0
  end

  test "loads plan from session when no plan_id param" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }
    get optimizer_path

    assert_response :ok
  end

  test "computes optimizer results when plan is selected" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }

    assert_response :ok
  end

  test "no plan selected renders without results" do
    sign_in @user
    get optimizer_path

    assert_response :ok
  end

  test "with no plans it points to the planner instead of offering plan selection" do
    @plan.destroy
    sign_in @user
    get optimizer_path

    assert_select ".optimizer-hint", text: /you have none yet/
    assert_select ".optimizer-plan-card--empty", count: 0
  end

  test "warns that results assume an empty inventory" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }

    assert_select ".optimizer-hint", text: /inventory is empty/
  end

  test "no inventory warning once something is owned" do
    @user.inventory_item_for(@shell_credit).update!(quantity: 100)
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }

    assert_select ".optimizer-hint", text: /inventory is empty/, count: 0
  end
end

class OptimizersControllerPlansModalTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "optimizer_modal@example.com", password: "password123")
  end

  test "a guest can open the plans modal" do
    get optimizer_plans_modal_path
    assert_response :ok
  end

  test "authenticated user can access plans modal" do
    sign_in @user
    get optimizer_plans_modal_path
    assert_response :ok
  end
end

class OptimizersControllerSelectPlanTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "optimizer_select@example.com", password: "password123", sol3_phase: 3)
    @weapon = Weapon.find_by!(name: "Kumokiri")

    @plan = Plan.create!(
      user: @user,
      subject: @weapon,
      plan_data: { "input" => {}, "output" => {} }
    )
  end

  test "a guest cannot select an account's plan" do
    post optimizer_select_plan_path, params: { plan_id: @plan.id }, headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_response :ok
    assert_no_match "Kumokiri", response.body
  end

  test "sets session and assigns selected plan" do
    sign_in @user
    post optimizer_select_plan_path,
      params: { plan_id: @plan.id },
      headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_response :ok
    assert_equal [ @plan.id.to_s ], session[:optimizer_plan_ids]
  end
end

class OptimizersControllerAdviseTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MemoryCacheTestHelper
  include LlmAskTestHelper

  setup do
    @user = User.create!(email: "optimizer_advise@example.com", password: "password123", sol3_phase: 3)
    @weapon = Weapon.find_by!(name: "Kumokiri")
    @shell_credit = Material.find_by!(name: "Shell Credit")
    @lf_whisperin_core = Material.find_by!(name: "LF Whisperin Core")

    @plan = Plan.create!(
      user: @user,
      subject: @weapon,
      plan_data: {
        "input" => {
          "current_level" => 1, "target_level" => 20,
          "current_ascension_rank" => 0, "target_ascension_rank" => 1
        },
        "output" => {
          @shell_credit.id => 25480,
          @lf_whisperin_core.id => 6
        }
      }
    )
  end

  test "unauthenticated user is redirected to sign in" do
    get optimizer_advise_path
    assert_redirected_to new_user_session_path
  end

  test "returns no content when no plan in session" do
    sign_in @user
    get optimizer_advise_path
    assert_response :no_content
  end

  test "first request answers pending and enqueues the job" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }

    assert_enqueued_with(job: FarmingAdviceJob, args: [ @user.id, [ @plan.id ] ]) do
      get optimizer_advise_path
    end

    assert_response :ok
    assert_select "[data-advisor-poll-target='pending']"
    assert_select ".optimizer-advisor-text", false
  end

  test "shows the limit notice when the daily advisor budget is spent" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }
    original = FarmingAdviceRequest.method(:user_daily_limit)
    FarmingAdviceRequest.define_singleton_method(:user_daily_limit) { 0 }

    assert_no_enqueued_jobs do
      get optimizer_advise_path
    end
    assert_select ".optimizer-advisor-text", text: FarmingAdviceRequest::LIMIT_MESSAGE
  ensure
    FarmingAdviceRequest.define_singleton_method(:user_daily_limit, original)
  end

  test "polling while the job is pending does not enqueue more jobs" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }
    get optimizer_advise_path

    assert_no_enqueued_jobs do
      get optimizer_advise_path
    end
    assert_select "[data-advisor-poll-target='pending']"
  end

  test "serves the advice once the job has run" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }
    get optimizer_advise_path
    perform_enqueued_jobs

    get optimizer_advise_path

    assert_response :ok
    assert_select ".optimizer-advisor-text", text: "Stub farming advice."
    assert_select "[data-advisor-poll-target='pending']", false
  end

  test "repeat visits are served from the cache without a job" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }
    get optimizer_advise_path
    perform_enqueued_jobs

    assert_no_enqueued_jobs do
      get optimizer_advise_path
      get optimizer_advise_path
    end
    assert_select ".optimizer-advisor-text", text: "Stub farming advice."
  end

  test "shows the fallback when the job could not get advice and stops polling" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }
    get optimizer_advise_path
    with_llm_response(LlmClient::FALLBACK_MESSAGE) { perform_enqueued_jobs }

    get optimizer_advise_path

    assert_select ".optimizer-advisor-text", text: LlmClient::FALLBACK_MESSAGE
    assert_select "[data-advisor-poll-target='pending']", false
  end

  test "returns ok with plan in session" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }
    get optimizer_advise_path
    assert_response :ok
  end
end

class OptimizersControllerWithoutSol3PhaseTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "optimizer_nophase@example.com", password: "password123")
    shell_credit = Material.find_by!(name: "Shell Credit")
    @plan = Plan.create!(
      user: @user,
      subject: Weapon.find_by!(name: "Kumokiri"),
      plan_data: { "input" => {}, "output" => { shell_credit.id => 25480 } }
    )
  end

  test "index with run=1 shows the phase gate instead of crashing" do
    sign_in @user

    get optimizer_path, params: { plan_id: @plan.id, run: 1 }

    assert_response :ok
    assert_select ".optimizer-gate"
  end

  test "advise returns no content instead of crashing" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }

    get optimizer_advise_path

    assert_response :no_content
  end
end

class OptimizersControllerSelectionTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @user = User.create!(email: "selection@example.com", password: "password123", sol3_phase: 3)
    @shell_credit = Material.find_by!(name: "Shell Credit")
    kumokiri, other_weapon = Weapon.where(name: "Kumokiri").to_a + Weapon.where.not(name: "Kumokiri").limit(1).to_a
    @plan_a = Plan.create!(user: @user, subject: kumokiri,
                           plan_data: { "input" => {}, "output" => { @shell_credit.id.to_s => 25480 } })
    @plan_b = Plan.create!(user: @user, subject: other_weapon,
                           plan_data: { "input" => {}, "output" => { @shell_credit.id.to_s => 1000 } })
    @stranger = User.create!(email: "selection_stranger@example.com", password: "password123")
    @foreign = Plan.create!(user: @stranger, subject: kumokiri, plan_data: { "input" => {}, "output" => {} })
    sign_in @user
  end

  def select_all
    post optimizer_select_plan_path, params: { all: 1 }, headers: { "Accept" => "text/vnd.turbo-stream.html" }
  end

  test "all plans can be selected and the card says so" do
    select_all

    assert_response :ok
    assert_includes response.body, "All plans (2)"
  end

  test "all plans stays dynamic: a plan created later is included" do
    select_all
    third = Plan.create!(user: @user, subject: Weapon.where.not(id: [ @plan_a.subject_id, @plan_b.subject_id ]).first,
                         plan_data: { "input" => {}, "output" => {} })

    get optimizer_path

    assert_includes response.body, "All plans (3)"
    assert third.persisted?
  end

  test "a chosen set of plans is stored and shown" do
    post optimizer_select_plan_path, params: { plan_ids: [ @plan_a.id, @plan_b.id ] },
                                     headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_equal [ @plan_a.id.to_s, @plan_b.id.to_s ], session[:optimizer_plan_ids]
    assert_includes response.body, "2 plans"
  end

  test "selecting a chosen set clears all-plans mode" do
    select_all
    post optimizer_select_plan_path, params: { plan_ids: [ @plan_a.id ] }, headers: { "Accept" => "text/vnd.turbo-stream.html" }

    get optimizer_path
    assert_not_includes response.body, "All plans"
    assert_includes response.body, @plan_a.subject.name
  end

  test "someone else's plan ids are ignored, not an error" do
    post optimizer_select_plan_path, params: { plan_ids: [ @foreign.id ] }, headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_response :ok
    assert_includes response.body, "SELECT A PLAN"
  end

  test "malformed selection params are harmless" do
    post optimizer_select_plan_path, params: { plan_ids: { "0" => "x" }, plan_id: [ "a" ] },
                                     headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_response :ok
  end

  test "running with all plans shows the combined deficit" do
    select_all
    get optimizer_path, params: { run: 1 }

    assert_response :ok
    assert_select ".optimizer-metrics"
  end

  test "advice for all plans enqueues one job covering every plan" do
    select_all
    get optimizer_path

    assert_enqueued_with(job: FarmingAdviceJob, args: [ @user.id, [ @plan_a.id, @plan_b.id ] ]) do
      get optimizer_advise_path
    end
  end

  test "the chooser lists plans as checkboxes inside a labelled group, pre-checked for the current set" do
    post optimizer_select_plan_path, params: { plan_ids: [ @plan_a.id ] }, headers: { "Accept" => "text/vnd.turbo-stream.html" }

    get optimizer_plans_modal_path

    assert_select "fieldset legend"
    assert_select "input[type=checkbox][name='plan_ids[]']", count: 2
    assert_select "input[type=checkbox][value='#{@plan_a.id}'][checked]"
    assert_select "input[type=checkbox][value='#{@plan_b.id}'][checked]", count: 0
    assert_select "button", text: "Use all plans (2)"
  end

  test "the chooser never lists another user's plans" do
    get optimizer_plans_modal_path

    assert_select "input[value='#{@foreign.id}']", count: 0
  end
end

class OptimizersControllerTimelineTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "timeline@example.com", password: "password123", sol3_phase: 3)
    @shell_credit = Material.find_by!(name: "Shell Credit")
    @plan = Plan.create!(user: @user, subject: Weapon.find_by!(name: "Kumokiri"),
                         plan_data: { "input" => {}, "output" => { @shell_credit.id.to_s => 25480 } })
    sign_in @user
  end

  test "the weekly claim limit sets the time when it is slower than regeneration" do
    @user.update!(sol3_phase: 7)
    weekly = Material.find_by!(name: "Dreamless Feather")
    @plan.update!(plan_data: { "input" => {}, "output" => { weekly.id.to_s => 26 } })   # 9 runs, 540 Waveplates
    get optimizer_path, params: { plan_id: @plan.id, run: 1 }

    assert_select ".optimizer-metric-value", text: "14 days"
    assert_select ".optimizer-metric-note", text: /\A\s*9 weekly boss runs, 3 claims a week\. Longer if you used this week's\.\s*\z/
  end

  test "results show the time the Waveplates needed take" do
    get optimizer_path, params: { plan_id: @plan.id, run: 1 }

    assert_select ".optimizer-metric-label", text: "Time needed"
    assert_select ".optimizer-metric-note", text: /At 240 Waveplates a day\./
    assert_select ".optimizer-metrics-footnote", text: /Includes 3:1 crafting/
  end

  test "a banked amount is counted and remembered for the session" do
    get optimizer_path, params: { plan_id: @plan.id, run: 1, waveplate_bank: 120 }

    assert_select ".optimizer-metric-note", text: /Counting the 120 you have now/
    assert_select "input#waveplate_bank[value='120']"

    get optimizer_path, params: { run: 1 }
    assert_select ".optimizer-metric-note", text: /Counting the 120/
  end

  test "an out-of-range or junk bank is clamped" do
    get optimizer_path, params: { plan_id: @plan.id, run: 1, waveplate_bank: 99_999 }
    assert_select "input#waveplate_bank[value='240']"

    get optimizer_path, params: { run: 1, waveplate_bank: "abc" }
    assert_select "input#waveplate_bank[value]", count: 0
    assert_select "input#waveplate_bank[placeholder='0']"
  end

  test "the bank field has a visible label and limits" do
    get optimizer_path, params: { plan_id: @plan.id }

    assert_select "label[for=waveplate_bank]", text: /Waveplates you have now/
    assert_select "input#waveplate_bank[type=number][min='0'][max='240']"
  end
end

class OptimizersControllerPriorityTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "optimizer_priority@example.com", password: "password123", sol3_phase: 3)
    shell = Material.find_by!(name: "Shell Credit")
    @plans = Weapon.limit(2).each_with_index.map do |weapon, index|
      Plan.create!(user: @user, subject: weapon, plan_data: { "input" => {}, "output" => { shell.id.to_s => 5000 * (index + 1) } })
    end
    sign_in @user
  end

  test "several plans show the farm-in-this-order panel in priority order" do
    get optimizer_path, params: { all: 1, run: 1 }

    assert_select ".optimizer-order h2", text: /FARM_IN_THIS_ORDER/
    assert_equal @plans.map { |plan| plan.subject.name }, css_select(".optimizer-order-name").map { |node| node.text.squish }
    assert_select ".optimizer-order-meta", text: /up to here in|ready now/, count: 2
  end

  test "reordering the plans reorders the panel" do
    PlanReorderer.call(plans: @user.plans.by_priority, plan: @plans.last, direction: "up")

    get optimizer_path, params: { all: 1, run: 1 }

    assert_equal @plans.reverse.map { |plan| plan.subject.name }, css_select(".optimizer-order-name").map { |node| node.text.squish }
  end

  test "a single plan has no order panel" do
    get optimizer_path, params: { plan_id: @plans.first.id, run: 1 }

    assert_select ".optimizer-order", count: 0
  end

  test "the panel is not shown before the optimizer is run" do
    get optimizer_path, params: { all: 1 }

    assert_select ".optimizer-order", count: 0
  end

  test "the banked Waveplates count in the panel's times" do
    get optimizer_path, params: { all: 1, run: 1, waveplate_bank: 0 }
    without_bank = css_select(".optimizer-order-meta").last.text.squish

    get optimizer_path, params: { all: 1, run: 1, waveplate_bank: 240 }
    with_bank = css_select(".optimizer-order-meta").last.text.squish

    assert_not_equal without_bank, with_bank
  end
end

class OptimizersControllerFinishSoonerTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "optimizer_sooner@example.com", password: "password123", sol3_phase: 7)
    @plan = create_plan(@user)
  end

  def create_plan(user, token = nil)
    PlanForm.new(subject_type: "Resonator", subject_id: Resonator.find_by!(name: "Aalto").id).save(user, token)
  end

  def as_guest(phase: "7")
    cookies[:guest_token] = "guest-sooner"
    cookies[:guest_sol3_phase] = phase
    create_plan(nil, "guest-sooner")
  end

  def texts(selector) = css_select("turbo-frame#finish-sooner #{selector}").map { |node| node.text.squish }

  # The frame shows what the service says for this player and plan.
  def assert_shows_options_of(player, plan)
    options = FinishSooner.call(user: player, plans: [ plan ])[:options]
    helpers = ApplicationController.helpers

    assert_equal 2, options.size
    assert_equal options.map { |option| helpers.finish_sooner_title(option) }, texts(".finish-sooner-name")
    assert_equal options.map { |option| helpers.finish_sooner_time(option) }, texts(".finish-sooner-saved")
    assert_equal options.map { |option| helpers.finish_sooner_note(option) }, texts(".finish-sooner-note")
    assert_equal "Aalto: stay at level 80 instead of 90", texts(".finish-sooner-name").first
    assert_equal "2 days sooner", texts(".finish-sooner-saved").first
  end

  test "the results page holds the frame once the optimizer is run" do
    sign_in @user
    frame = "turbo-frame#finish-sooner[src='#{optimizer_finish_sooner_path}']"

    get optimizer_path, params: { plan_id: @plan.id }
    assert_select frame, count: 0
    get optimizer_path, params: { run: 1 }
    assert_select frame
  end

  test "a guest's results page holds the frame too" do
    plan = as_guest
    get optimizer_path, params: { plan_id: plan.id, run: 1 }

    assert_select "turbo-frame#finish-sooner[src='/app/optimizer/finish-sooner']"
  end

  test "shows the options for the selected plans" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }
    get optimizer_finish_sooner_path

    assert_response :ok
    assert_shows_options_of(@user, @plan)
  end

  test "shows a guest their options" do
    plan = as_guest
    get optimizer_path, params: { plan_id: plan.id }
    get optimizer_finish_sooner_path

    assert_response :ok
    assert_shows_options_of(Guest.new(token: "guest-sooner", sol3_phase: "7"), plan)
  end

  test "the banked Waveplates in the session count" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }
    get optimizer_finish_sooner_path
    assert_match "Everything is done in 20 days 4 h.", texts(".finish-sooner-note").first

    get optimizer_path, params: { waveplate_bank: 240 }
    get optimizer_finish_sooner_path
    assert_match "Everything is done in 19 days 4 h.", texts(".finish-sooner-note").first
  end

  test "no content without a selection or a SOL3 phase" do
    sign_in @user
    get optimizer_finish_sooner_path
    assert_response :no_content

    get optimizer_path, params: { plan_id: @plan.id }
    @user.update!(sol3_phase: nil)
    get optimizer_finish_sooner_path
    assert_response :no_content
  end

  test "someone else's plan is not shown" do
    other = User.create!(email: "optimizer_sooner_other@example.com", password: "password123", sol3_phase: 7)
    sign_in other
    get optimizer_path, params: { plan_id: @plan.id }
    get optimizer_finish_sooner_path

    assert_response :no_content
    assert_no_match "Aalto", response.body
  end

  test "the frame is empty when there is nothing to farm" do
    @plan.update!(plan_data: { "input" => {}, "output" => {} })
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }
    get optimizer_finish_sooner_path

    assert_response :ok
    assert_select "turbo-frame#finish-sooner"
    assert_empty texts("*")
  end

  test "says when no small change would save time" do
    feather = Material.find_by!(name: "Dreamless Feather")
    @plan.update!(plan_data: { "input" => {}, "output" => { feather.id.to_s => 26 } })
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }
    get optimizer_finish_sooner_path

    assert_select ".optimizer-order-note", text: "No small change to these plans would save time."
  end

  test "leaves the stored plans unchanged" do
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id }
    before = Plan.order(:id).pluck(:id, :plan_data, :position, :updated_at)
    get optimizer_finish_sooner_path

    assert_equal before, Plan.order(:id).pluck(:id, :plan_data, :position, :updated_at)
  end

  test "never sends the session cookie, so a slow response cannot undo a newer selection" do
    weapon = PlanForm.new(subject_type: "Weapon", subject_id: Weapon.find_by!(name: "Kumokiri").id).save(@user, nil)
    sign_in @user
    get optimizer_path, params: { plan_id: @plan.id, run: 1 }
    when_the_page_loaded = cookies.to_hash

    post optimizer_select_plan_path, params: { plan_ids: [ weapon.id ] }, headers: { "Accept" => "text/vnd.turbo-stream.html" }
    after_selecting = cookies.to_hash
    when_the_page_loaded.each { |name, value| cookies[name] = value }
    get optimizer_finish_sooner_path # left with the page's cookie, answers late

    assert_response :ok
    assert_not_includes response.cookies.keys, session_cookie
    after_selecting.each { |name, value| cookies[name] = value }
    response.cookies.each { |name, value| cookies[name] = value }
    get optimizer_path, params: { run: 1 }
    assert_select ".optimizer-plan-name", text: "Kumokiri"
  end

  test "sends no session cookie without content either" do
    sign_in @user
    get optimizer_finish_sooner_path

    assert_response :no_content
    assert_not_includes response.cookies.keys, session_cookie
  end

  test "a guest's visit is noted by the pages, not by this response" do
    plan = as_guest
    get optimizer_path, params: { plan_id: plan.id, run: 1 }
    assert_equal Date.current.iso8601, session[:guest_seen_on]

    travel 1.day do
      get optimizer_finish_sooner_path
      assert_response :ok
      assert_not_includes response.cookies.keys, session_cookie
      assert_in_delta Time.current, plan.reload.updated_at, 5.seconds

      get optimizer_path
      assert_equal Date.current.iso8601, session[:guest_seen_on]
    end
  end

  private

  def session_cookie = Rails.application.config.session_options[:key]
end

class OptimizersControllerFinishSoonerCacheTest < ActionDispatch::IntegrationTest
  include MemoryCacheTestHelper

  setup do
    @user = User.create!(email: "optimizer_cache@example.com", password: "password123", sol3_phase: 7)
    @aalto = create_plan("Resonator", "Aalto")
    @kumokiri = create_plan("Weapon", "Kumokiri")
    sign_in @user
    get optimizer_path, params: { all: 1 }
  end

  test "the second request is served without working it out again" do
    first = nil
    assert_equal 1, calls { first = panel }
    assert_equal 0, calls { assert_equal first, panel }
    assert_match "turbo-frame", first
    assert_equal "text/html", response.media_type
  end

  test "anything that changes the answer works it out again" do
    core = Material.find_by!(name: "LF Whisperin Core")
    {
      "a plan" => -> { @aalto.update!(plan_data: @aalto.plan_data.deep_merge("output" => { core.id.to_s => 999 })) },
      "the order" => -> { PlanReorderer.call(plans: @user.plans.by_priority, plan: @kumokiri, direction: "up") },
      "the inventory" => -> { @user.inventory_item_for(core).update!(quantity: 5) },
      "the quantity owned" => -> { @user.inventory_item_for(core).update!(quantity: 6) },
      "the SOL3 phase" => -> { @user.update!(sol3_phase: 6) },
      "the banked Waveplates" => -> { get optimizer_path, params: { waveplate_bank: 200 } },
      "the selection" => -> { get optimizer_path, params: { plan_id: @aalto.id } }
    }.each do |what, change|
      panel
      change.call
      assert_equal 1, calls { panel }, what
    end
  end

  test "it is kept for 10 minutes" do
    panel

    travel(9.minutes) { assert_equal 0, calls { panel } }
    travel(11.minutes) { assert_equal 1, calls { panel } }
  end

  test "the same plans give different people different entries, with nothing personal in them" do
    mine = panel
    other = User.create!(email: "optimizer_cache_other@example.com", password: "password123", sol3_phase: 7)
    create_plan("Resonator", "Aalto", other)
    create_plan("Weapon", "Kumokiri", other)
    sign_in other
    get optimizer_path, params: { all: 1 }

    assert_equal 1, calls { panel }
    [ @user.email, @user.shown_name, "authenticity_token", "nonce" ].each { |personal| assert_not_includes mine, personal }
  end

  test "an error is not cached" do
    original = FinishSooner.method(:call)
    FinishSooner.define_singleton_method(:call) { |**| raise "boom" }
    assert_raises(RuntimeError) { panel }
    FinishSooner.singleton_class.remove_method(:call)

    assert_equal 1, calls { panel }
    assert_response :ok
  ensure
    FinishSooner.singleton_class.remove_method(:call) if FinishSooner.singleton_methods(false).include?(:call)
    assert_equal original.owner, FinishSooner.method(:call).owner
  end

  private

  def create_plan(type, name, user = @user)
    PlanForm.new(subject_type: type, subject_id: type.constantize.find_by!(name: name).id).save(user, nil)
  end

  def panel
    get optimizer_finish_sooner_path
    response.body
  end

  # How many times FinishSooner runs during the block.
  def calls
    count = 0
    original = FinishSooner.method(:call)
    FinishSooner.define_singleton_method(:call) do |**arguments|
      count += 1
      original.call(**arguments)
    end
    yield
    count
  ensure
    FinishSooner.singleton_class.remove_method(:call)
  end
end

class OptimizersControllerSelectionResultsTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html" }.freeze

  setup do
    @user = User.create!(email: "optimizer_selection_results@example.com", password: "password123")
    @weapon = Weapon.find_by!(name: "Kumokiri")
    sign_in @user
  end

  test "choosing plans shows no results until the optimizer is run" do
    @user.update!(sol3_phase: 7)
    PlanForm.new(levels).save(@user, nil)
    post optimizer_select_plan_path, params: { all: 1 }, headers: STREAM

    assert_select "turbo-stream[target=main_content] .optimizer-plan-name", text: "All plans (1)"
    assert_select "turbo-stream[target=main_content] .optimizer-metrics", count: 0
    assert_select "#optimizer-empty-inventory"
  end

  private

  def levels(**changes)
    { subject_type: "Weapon", subject_id: @weapon.id, current_level: 1, target_level: 20, current_ascension_rank: 0, target_ascension_rank: 1 }.merge(changes)
  end
end
