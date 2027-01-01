require "test_helper"

class Api::V1::OptimizerControllerTest < ActionDispatch::IntegrationTest
  EMPTY = {
    "plans" => [],
    "sol3_phase" => 7,
    "totals" => { "estimated_runs" => 0, "waveplate_cost" => 0 },
    "time_needed" => {
      "minutes" => 0, "days" => 0, "hours" => 0, "waveplate_bank" => 0,
      "weekly_boss_runs" => 0, "limited_by_weekly_claims" => false
    },
    "places" => [],
    "no_extra_runs" => {},
    "not_counted" => {},
    "no_waveplate_source" => {}
  }.freeze
  NEEDS = {
    "Storm-Etched Stone" => 1, "Rage Tacet Core" => 46, "Shell Credit" => 50_000,
    "LF Whisperin Core" => 6, "Mysterious Code" => 2
  }.freeze

  setup do
    @user = User.create!(email: "api_optimizer@example.com", password: "password123", sol3_phase: 7)
    @headers = { "Authorization" => "Bearer #{@user.api_keys.create!(name: "Test Key").raw_token}" }
  end

  test "answers with the runs, the time and where each material comes from" do
    plan = plan_needing(NEEDS)

    optimizer(plan_ids: plan.id, waveplate_bank: 100)

    assert_response :ok
    assert_equal %w[plans sol3_phase totals time_needed places no_extra_runs not_counted no_waveplate_source], response.parsed_body.keys
    assert_equal({
      "plans" => [ { "id" => plan.id, "subject_name" => "Kumokiri", "subject_type" => "Weapon" } ],
      "sol3_phase" => 7,
      "totals" => { "estimated_runs" => 12, "waveplate_cost" => 700 },
      "time_needed" => {
        "minutes" => 3600, "days" => 2, "hours" => 12, "waveplate_bank" => 100,
        "weekly_boss_runs" => 0, "limited_by_weekly_claims" => false
      },
      "places" => [
        {
          "sources" => [ "Inferno Rider" ],
          "source_type" => "boss_challenge",
          "estimated_runs" => 11,
          "waveplate_cost" => 660,
          "waveplate_cost_per_run" => 60,
          "materials" => { "rage_tacet_core" => { "deficit" => 46, "from_other_runs" => 0 } },
          "also_gives" => { "shell_credit" => 105_600, "advanced_resonance_potion" => 39, "advanced_energy_core" => 39 }
        },
        {
          "sources" => [ "Midnight Tempest" ],
          "source_type" => "forgery_challenge",
          "estimated_runs" => 1,
          "waveplate_cost" => 40,
          "waveplate_cost_per_run" => 40,
          "materials" => { "storm_etched_stone" => { "deficit" => 1, "from_other_runs" => 0 } },
          "also_gives" => { "shell_credit" => 4000 }
        }
      ],
      "no_extra_runs" => { "shell_credit" => { "deficit" => 50_000, "from_other_runs" => 109_600 } },
      "not_counted" => {},
      "no_waveplate_source" => { "mysterious_code" => 2, "lf_whisperin_core" => 6 }
    }, response.parsed_body)
  end

  test "gives the same numbers as the site" do
    weapon = plan_needing(NEEDS)
    resonator = planned("Resonator", Resonator.find_by!(name: "Chisa"))
    other = planned("Weapon", Weapon.where.not(name: "Kumokiri").order(:name).first)
    sign_in @user

    assert_same_as_site([ weapon ])
    assert_same_as_site(nil)
    types = response.parsed_body["places"].map { |place| place["source_type"] }
    assert_includes types, "weekly_challenge"
    assert_includes types, "forgery_challenge"
    assert_includes types, "simulation_challenge"
    assert_same_as_site([ resonator, other ], bank: 100)

    @user.update!(sol3_phase: 2)
    locked = plan_needing({ "Storm-Etched Stone" => 5, "Rage Tacet Core" => 3 }, weapon: Weapon.where.not(id: [ weapon.subject_id, other.subject_id ]).first)
    assert_same_as_site([ locked ])
    assert_equal({ "storm_etched_stone" => 5 }, response.parsed_body["not_counted"])
  end

  test "puts every missing material in one group, and the places add up" do
    first = plan_needing(NEEDS)
    second = planned("Resonator", Resonator.find_by!(name: "Chisa"))
    @user.update!(sol3_phase: 2)

    optimizer

    body = response.parsed_body
    keys = body["places"].flat_map { |place| place["materials"].keys } +
      %w[no_extra_runs not_counted no_waveplate_source].flat_map { |group| body[group].keys }
    needed = [ first, second ].flat_map { |plan| plan.plan_data["output"].keys }.map(&:to_i).uniq
    assert_equal Material.where(id: needed).map(&:snake_case_name).sort, keys.sort
    assert_equal body["totals"]["estimated_runs"], body["places"].sum { |place| place["estimated_runs"] }
    assert_equal body["totals"]["waveplate_cost"], body["places"].sum { |place| place["waveplate_cost"] }
  end

  test "inventory lowers the runs, down to nothing for a covered plan" do
    plan_needing(NEEDS)
    owns("Rage Tacet Core" => 30)

    optimizer

    assert_equal 4, response.parsed_body["places"].first["estimated_runs"]

    owns(NEEDS)
    optimizer

    body = response.parsed_body
    assert_equal EMPTY.except("plans"), body.except("plans")
  end

  test "lists what does not drop at this SOL3 phase yet" do
    plan_needing(NEEDS)
    @user.update!(sol3_phase: 2)

    optimizer

    body = response.parsed_body
    assert_equal({ "storm_etched_stone" => 1 }, body["not_counted"])
    assert_equal [ [ "Inferno Rider" ] ], body["places"].map { |place| place["sources"] }
    assert_equal({ "estimated_runs" => 46, "waveplate_cost" => 2760 }, body["totals"])
  end

  test "waits for the weekly claims when they take longer than the Waveplates" do
    plan_needing({ "Dreamless Feather" => 26 })

    optimizer

    assert_response :ok
    assert_equal({ "estimated_runs" => 9, "waveplate_cost" => 540 }, response.parsed_body["totals"])
    assert_equal({
      "minutes" => 20_160, "days" => 14, "hours" => 0, "waveplate_bank" => 0,
      "weekly_boss_runs" => 9, "limited_by_weekly_claims" => true
    }, response.parsed_body["time_needed"])
  end

  test "lists the plans by priority, not by when they were made" do
    older = plan_needing({ "Shell Credit" => 1000 })
    newer = planned("Weapon", Weapon.where.not(name: "Kumokiri").first)
    older.update_column(:position, 2)
    newer.update_column(:position, 1)

    [ {}, { plan_ids: [ older.id, newer.id ] } ].each do |params|
      optimizer(params)

      assert_equal [ newer.id, older.id ], response.parsed_body["plans"].map { |plan| plan["id"] }, params.inspect
    end
  end

  test "takes plan ids as text or a list, once each, in priority order" do
    first = plan_needing({ "Shell Credit" => 1000 })
    second = planned("Weapon", Weapon.where.not(name: "Kumokiri").first)

    optimizer(plan_ids: "#{second.id}, #{first.id},#{second.id}")
    as_text = response.parsed_body
    optimizer(plan_ids: [ second.id, first.id, first.id ])

    assert_response :ok
    assert_equal as_text, response.parsed_body
    assert_equal [ first.id, second.id ], as_text["plans"].map { |plan| plan["id"] }

    optimizer(plan_ids: first.id.to_s)

    assert_equal [ first.id ], response.parsed_body["plans"].map { |plan| plan["id"] }
  end

  test "takes all of the user's plans, and only theirs, when none are chosen" do
    mine = [ plan_needing({ "Shell Credit" => 1000 }), planned("Resonator", Resonator.find_by!(name: "Chisa")) ]
    plan_needing({ "Shell Credit" => 9 }, user: stranger)

    optimizer

    assert_equal mine.map(&:id), response.parsed_body["plans"].map { |plan| plan["id"] }
  end

  test "an id that is not the user's is a 404" do
    mine = plan_needing(NEEDS)
    theirs = plan_needing(NEEDS, user: stranger)
    guest = Plan.create!(guest_token: "someone", subject: mine.subject, plan_data: { "input" => {}, "output" => {} })

    [ theirs.id, "#{mine.id},#{theirs.id}", [ mine.id, theirs.id ], guest.id, 0, 10**30 ].each do |plan_ids|
      optimizer(plan_ids: plan_ids)

      assert_equal [ 404, { "error" => "Record not found" } ], answer, plan_ids.inspect
    end
  end

  test "rejects plan_ids that are not a list of ids" do
    plan_needing(NEEDS)
    expected = [ 422, { "error" => "plan_ids must be a list of plan ids, such as 12,15" } ]

    [ "plan_ids=", "plan_ids=1,,2", "plan_ids=1,", "plan_ids=,", "plan_ids=abc", "plan_ids[a]=1", "plan_ids[]=", "plan_ids[][a]=1" ].each do |query|
      get "/api/v1/optimizer?#{query}", headers: @headers

      assert_equal expected, answer, query
    end
    get "/api/v1/optimizer?plan_ids=%00", headers: @headers
    assert_equal [ 400, { "error" => "Invalid request parameters" } ], answer
  end

  test "rejects a waveplate_bank outside 0 to 240" do
    plan_needing(NEEDS)
    expected = [ 422, { "error" => "waveplate_bank must be an integer between 0 and 240" } ]

    [ "-1", "241", "3abc", "", "1.5" ].map { |value| "waveplate_bank=#{value}" }.push("waveplate_bank[]=3", "waveplate_bank[a]=3").each do |query|
      get "/api/v1/optimizer?#{query}", headers: @headers

      assert_equal expected, answer, query
    end

    [ 0, 240 ].each do |bank|
      optimizer(waveplate_bank: bank)

      assert_response :ok
      assert_equal bank, response.parsed_body.dig("time_needed", "waveplate_bank")
    end
  end

  test "needs a SOL3 phase" do
    plan_needing(NEEDS)
    @user.update!(sol3_phase: nil)

    optimizer

    assert_equal [ 422, { "error" => "SOL3 Phase not set. Use PATCH /api/v1/profile to set it." } ], answer
  end

  test "needs a key" do
    get "/api/v1/optimizer"

    assert_response :unauthorized
  end

  test "is all zeros without plans" do
    optimizer

    assert_equal [ 200, EMPTY ], answer
  end

  test "shows no internal fields" do
    plan_needing(NEEDS)

    optimizer

    assert_response :ok
    %w[guest_token email user_id subject_id material_id].push(@user.email).each do |text|
      assert_not_includes response.body, text
    end
  end

  test "stays within a bounded number of queries" do
    plan_needing(NEEDS)
    assert_operator queries { optimizer }, :<=, 18 # measured at 12, and 13 with more plans

    planned("Resonator", Resonator.find_by!(name: "Chisa"))
    Weapon.where.not(name: "Kumokiri").limit(2).each { |weapon| planned("Weapon", weapon) }

    assert_operator queries { optimizer }, :<=, 18
    assert_equal 4, response.parsed_body["plans"].size
  end

  private

  def optimizer(params = {})
    get "/api/v1/optimizer", params: params, headers: @headers
  end

  def answer
    [ response.status, response.parsed_body ]
  end

  def stranger
    @stranger ||= User.create!(email: "api_optimizer_other@example.com", password: "password123")
  end

  def plan_needing(needs, user: @user, weapon: Weapon.find_by!(name: "Kumokiri"))
    output = needs.to_h { |name, quantity| [ Material.find_by!(name: name).id, quantity ] }
    Plan.create!(user: user, subject: weapon, plan_data: { "input" => {}, "output" => output })
  end

  def planned(type, subject)
    PlanForm.new(subject_type: type, subject_id: subject.id).save(@user, nil).tap { |plan| assert plan, subject.name }
  end

  def owns(quantities)
    quantities.each { |name, quantity| @user.inventory_item_for(Material.find_by!(name: name)).update!(quantity: quantity) }
  end

  def queries
    count = 0
    counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    assert_response :ok
    count
  end

  # Asks the API and the site about the same plans (nil: all) and compares them.
  # Leaves the API's answer in `response`.
  def assert_same_as_site(plans, bank: 0)
    selection = plans ? { plan_ids: plans.map(&:id) } : { all: 1 }
    get optimizer_path, params: selection.merge(run: 1, waveplate_bank: bank)
    values = css_select(".optimizer-metric-value").map { |node| node.text.squish.delete(",") }
    cards = css_select(".optimizer-material-card").to_h do |card|
      [ card.at_css(".optimizer-material-name").text,
        [ card.at_css(".optimizer-material-cost").text.squish.delete(","), card.css(".optimizer-source-chip").map { |chip| chip.text.strip } ] ]
    end
    locked = css_select(".optimizer-locked").text[/(\d+) material/, 1].to_i

    optimizer(plans ? { plan_ids: plans.map(&:id), waveplate_bank: bank } : { waveplate_bank: bank })

    body = response.parsed_body
    cost = body.dig("totals", "waveplate_cost")
    time = cost.zero? ? "Nothing to farm" : ApplicationController.helpers.waveplate_duration(body.dig("time_needed", "minutes"))
    assert_equal [ cost.to_s, "#{body.dig("totals", "estimated_runs")} runs", time ], values
    names = Material.all.index_by(&:snake_case_name).transform_values(&:name)
    body["places"].each do |place|
      runs = place["estimated_runs"]
      place["materials"].each_key do |key|
        text, chips = cards.fetch(names.fetch(key))
        assert_match(/\A#{runs} #{"run".pluralize(runs)} · #{place["waveplate_cost"]}\b/, text, key)
        assert_equal place["sources"], chips, key
      end
    end
    assert_equal locked, body["not_counted"].size
  end
end
