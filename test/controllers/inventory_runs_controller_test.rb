require "test_helper"

class InventoryRunsControllerTest < ActionDispatch::IntegrationTest
  TOKEN = "guest-log-run".freeze

  setup do
    cookies[:guest_token] = TOKEN
    cookies[:guest_sol3_phase] = "7"
    @guest = Guest.new(token: TOKEN, sol3_phase: "7")
    @garden = Source.find_by!(name: "Garden of Salvation")
    @inert = Material.find_by!(name: "Inert Metallic Drip")
    @shell = Material.find_by!(name: "Shell Credit")
  end

  def quantity_of(owner, material) = owner.inventory_items.find_by(material: material)&.quantity

  def preview(place: @garden.id, runs: 3)
    get new_inventory_run_path(place: place, runs: runs)
    assert_response :ok
    css_select("input[name=token]").first["value"]
  end

  def typed = css_select("input[name^='got[']").to_h { |input| [ input["name"][/\d+/], input["value"].to_s ] }

  def confirm(token, got: {}, **options)
    post inventory_runs_path, params: { place: @garden.id, runs: 3, token: token, got: got }, **options
  end

  def assert_logs_a_run(owner)
    token = preview

    assert_select "[role=dialog] h2", text: "Log a run: Garden of Salvation"
    assert_select "label[for=got_#{@inert.id}]", text: "Inert Metallic Drip"
    assert_select "input#got_#{@inert.id}[value='19'][aria-describedby=got_#{@inert.id}_note]"
    assert_select "#got_#{@inert.id}_note", text: /average 19.2,\s+you have 0/
    assert_select "input[type=submit][value='Add 3 runs to inventory']"
    assert_nil quantity_of(owner, @inert)

    token
  end

  test "a guest sees the averages, corrects them, adds them and gets new results" do
    plan = Plan.create!(guest_token: TOKEN, subject: Weapon.find_by!(name: "Kumokiri"),
                        plan_data: { "input" => {}, "output" => { @inert.id.to_s => 30 } })
    get optimizer_path(plan_id: plan.id, run: 1)
    assert_select "section.log-run select#log_run_place option", minimum: 1
    assert_select ".optimizer-material-deficit", text: "-30"

    token = assert_logs_a_run(@guest)
    confirm(token, got: typed.merge(@inert.id.to_s => "25"))

    assert_redirected_to optimizer_path(run: 1)
    assert_equal "Added the drops from 3 runs of Garden of Salvation to your inventory.", flash[:notice]
    assert_equal [ 25, 12_000 ], [ quantity_of(@guest, @inert), quantity_of(@guest, @shell) ]

    follow_redirect!
    assert_select ".optimizer-material-deficit", text: "-30", count: 0
  end

  test "an account gets a flash, a closed dialog and reloading results" do
    user = User.create!(email: "runs@example.com", password: "password123", sol3_phase: 7)
    sign_in user
    token = assert_logs_a_run(user)

    confirm(token, got: typed, as: :turbo_stream)

    assert_response :ok
    assert_select "turbo-stream[action=update][target=flash-container]", text: /Added the drops from 3 runs of Garden of Salvation/
    assert_select "turbo-stream[action=update][target=modal]"
    assert_select "turbo-stream[action=remove][target=optimizer-empty-inventory]"
    assert_select "turbo-stream[action=replace][target=optimizer-results] turbo-frame#optimizer-results[src=?][tabindex='-1']",
      optimizer_path(run: 1)
    assert_equal 19, quantity_of(user, @inert)
  end

  test "one run is named in the singular" do
    token = preview(runs: 1)
    post inventory_runs_path, params: { place: @garden.id, runs: 1, token: token }

    assert_equal "Added the drops from 1 run of Garden of Salvation to your inventory.", flash[:notice]
  end

  test "submitting twice adds once and offers a fresh preview" do
    token = preview
    got = typed.merge(@inert.id.to_s => "25")
    2.times { confirm(token, got: got) }

    assert_response :unprocessable_content
    assert_select "[role=alert]", text: /nothing was added/
    assert_select "input#got_#{@inert.id}[value='25']"
    assert_equal 25, quantity_of(@guest, @inert)

    fresh = css_select("input[name=token]").first["value"]
    assert_not_equal token, fresh
    confirm(fresh, got: got)
    assert_equal 50, quantity_of(@guest, @inert)
  end

  test "correcting a typo on a repeat of an old form does not add the run twice" do
    token = preview
    got = typed
    confirm(token, got: got)

    confirm(token, got: got.merge(@inert.id.to_s => "6x"))
    assert_response :unprocessable_content
    assert_equal token, css_select("input[name=token]").first["value"]

    confirm(css_select("input[name=token]").first["value"], got: got)
    assert_select "[role=alert]", text: /inventory or SOL3 phase changed/
    assert_equal 19, quantity_of(@guest, @inert)
  end

  test "a token that is not a string comes back empty after a bad entry" do
    token = preview
    confirm({ a: 1 }, got: typed.merge(@inert.id.to_s => "6x"))

    assert_select "input[name=token][value='']"
    assert_not_equal "", token
  end

  test "the confirm button names the number of runs" do
    preview(runs: 1)
    assert_select "input[type=submit][value='Add 1 run to inventory']"
    preview(runs: 3)
    assert_select "input[type=submit][value='Add 3 runs to inventory']"
  end

  test "each problem has its status and text" do
    get new_inventory_run_path(place: "nope")
    assert_response :not_found
    assert_select "[role=alert]", text: /That place is not available/
    post inventory_runs_path, params: { place: "0", token: "x" }
    assert_response :not_found

    [ 0, 51 ].each do |runs|
      get new_inventory_run_path(place: @garden.id, runs: runs)
      assert_response :unprocessable_content
      assert_select "[role=alert]", text: /Runs must be a whole number from 1 to 50/
      assert_select "input#run_log_runs"
      assert_select "input[name=token]", count: 0
      post inventory_runs_path, params: { place: @garden.id, runs: runs, token: "x" }
      assert_response :unprocessable_content
    end

    cookies[:guest_sol3_phase] = "2"
    get new_inventory_run_path(place: @garden.id)
    assert_response :ok
    assert_select ".level-up-intro", text: /no drops for Garden of Salvation at SOL3 phase 2/
    post inventory_runs_path, params: { place: @garden.id, token: "x" }
    assert_response :unprocessable_content

    cookies[:guest_sol3_phase] = ""
    get new_inventory_run_path(place: @garden.id)
    assert_response :ok
    assert_select ".level-up-intro", text: /Set your SOL3 phase first/
    assert_select "a[href=?]", authenticated_root_path, text: "Go to the Dashboard"
    assert_equal 0, @guest.inventory_items.count
  end

  test "a bad quantity keeps what was typed and saves nothing" do
    token = preview
    confirm(token, got: typed.merge(@inert.id.to_s => "lots"))

    assert_response :unprocessable_content
    assert_select "[role=alert]", text: /Inert Metallic Drip: enter a whole number/
    assert_select "input#got_#{@inert.id}[aria-invalid=true][value=lots]"
    assert_equal 0, @guest.inventory_items.count
  end

  test "odd params do not raise" do
    get new_inventory_run_path, params: { place: { a: 1 } }
    assert_response :not_found
    get new_inventory_run_path(place: @garden.id), params: { got: "x", runs: { a: 1 } }
    assert_response :unprocessable_content

    token = preview
    confirm(token, got: "x")
    assert_response :redirect
    confirm({ a: 1 }, got: { @inert.id.to_s => { a: 1 } })
    assert_response :unprocessable_content
    post inventory_runs_path, params: { place: @garden.id }
    assert_response :unprocessable_content
  end

  test "another owner's inventory never changes" do
    other = User.create!(email: "runs_other@example.com", password: "password123")
    other.save_inventory(@inert.id => 4)
    stranger = Guest.new(token: "guest-stranger")
    stranger.save_inventory(@inert.id => 5)

    confirm(preview, got: typed)

    assert_equal [ 4, 5 ], [ quantity_of(other, @inert), quantity_of(stranger, @inert) ]
  end

  test "the dialog for a Turbo frame has no layout" do
    get new_inventory_run_path(place: @garden.id), headers: { "Turbo-Frame" => "modal" }

    assert_response :ok
    assert_select "turbo-frame#modal [role=dialog]"
    assert_select "nav", count: 0
  end
end
