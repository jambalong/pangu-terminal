require "test_helper"

# A read-only key may only read. The routes come from the app, so an endpoint
# added later is covered without changing this test.
class Api::V1::WriteAccessTest < ActionDispatch::IntegrationTest
  WRITE_VERBS = %w[POST PATCH PUT DELETE].freeze

  setup do
    @user = User.create!(email: "write-access@example.com", password: "password123", sol3_phase: 3)
    @plan = PlanForm.new(subject_type: "Weapon", subject_id: Weapon.find_by!(name: "Kumokiri").id).save(@user, nil)
    @user.inventory_item_for(Material.find_by!(name: "Shell Credit")).update!(quantity: 7)
    @read_only = bearer(@user.api_keys.create!(name: "Reader"))
    @writer = bearer(@user.api_keys.create!(name: "Writer", can_write: true))
  end

  test "new keys are read only" do
    assert_not @user.api_keys.create!(name: "Third").can_write?
  end

  test "every write route refuses a read-only key and changes nothing" do
    assert_includes write_routes, [ "post", "/api/v1/plans" ]
    assert_includes write_routes, [ "patch", "/api/v1/profile" ]
    before = snapshot

    write_routes.each do |verb, path|
      send(verb, path, params: { sol3_phase: 6, shell_credit: 1, target_level: 20 }, headers: @read_only, as: :json)

      assert_equal [ 403, { "error" => "This API key is read only" } ], [ response.status, response.parsed_body ], "#{verb} #{path}"
    end
    assert_equal before, snapshot
  end

  test "every write route answers 401 without a key or with a bad one" do
    write_routes.each do |verb, path|
      [ {}, { "Authorization" => "Bearer nope" } ].each do |headers|
        send(verb, path, headers: headers, as: :json)

        assert_equal [ 401, { "error" => "Unauthorized" } ], [ response.status, response.parsed_body ], "#{verb} #{path}"
      end
    end
  end

  test "every write route lets a writing key past the check" do
    write_routes.each do |verb, path|
      send(verb, path, headers: @writer, as: :json)

      assert_not_includes [ 401, 403, 500 ], response.status, "#{verb} #{path}"
    end
  end

  test "every read route takes a read-only key, with GET and HEAD" do
    assert_not_empty read_routes

    read_routes.each do |path|
      %i[get head].each do |verb|
        send(verb, path, headers: @read_only)

        assert_response :ok, "#{verb} #{path}"
      end
    end
  end

  private

  def bearer(key)
    { "Authorization" => "Bearer #{key.raw_token}" }
  end

  def api_routes
    Rails.application.routes.routes.select do |route|
      route.defaults[:controller].to_s.start_with?("api/v1/") && route.defaults[:action] != "handle_not_found"
    end
  end

  # A route that takes any verb counts for all of them. The id is the user's own plan.
  def write_routes
    api_routes.flat_map do |route|
      verbs = route.verb.present? ? route.verb.split("|") : WRITE_VERBS
      (verbs & WRITE_VERBS).map { |verb| [ verb.downcase, path_for(route) ] }
    end
  end

  def read_routes
    api_routes.select { |route| route.verb.blank? || route.verb.include?("GET") }.map { |route| path_for(route) }
  end

  def path_for(route)
    route.path.spec.to_s.delete_suffix("(.:format)").gsub(/:\w+/, @plan.id.to_s)
  end

  def snapshot
    [ @user.reload.sol3_phase, @user.plans.reload.map(&:attributes), @user.inventory_items.order(:id).pluck(:material_id, :quantity) ]
  end
end
