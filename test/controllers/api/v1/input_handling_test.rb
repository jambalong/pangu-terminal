require "test_helper"

# Input a client can get wrong is answered with a JSON 4xx, never a 500, and valid
# requests keep the answers v1 clients rely on.
class Api::V1::InputHandlingTest < ActionDispatch::IntegrationTest
  WEAPON = {
    subject_type: "Weapon", subject_name: "Kumokiri",
    current_level: 1, target_level: 20, current_ascension_rank: 0, target_ascension_rank: 1
  }.freeze
  RESONATOR = WEAPON.merge(subject_type: "Resonator", subject_name: "Chisa").freeze
  NOT_WHOLE = [ "3abc", "abc", "", " ", "1_0", "0x3", 3.5, 1e300, true, [ 3 ], { a: 3 } ].freeze

  setup do
    @user = User.create!(email: "input@example.com", password: "password123", sol3_phase: 5)
    @headers = { "Authorization" => "Bearer #{@user.api_keys.create!(name: "Test Key", can_write: true).raw_token}" }
  end

  test "an unknown subject_type is a 422" do
    [ "Nope", "User", "String", "Kernel", "weapon", "Material", "", nil, 5, [ "Weapon" ], { a: 1 } ].each do |value|
      post_plan WEAPON.merge(subject_type: value)

      assert_equal [ 422, { "errors" => [ "subject_type must be Resonator or Weapon." ] } ], answer, value.inspect
    end
  end

  test "a subject_name that matches nothing is a 404" do
    [ "Nobody", "x" * 2_000, "", nil, 5, true, [ "Kumokiri" ], { a: 1 } ].each do |value|
      post_plan WEAPON.merge(subject_name: value)

      assert_equal [ 404, { "error" => "Subject not found" } ], answer, value.inspect
    end
  end

  test "a level that is not a whole number is a 422 and saves nothing" do
    [ "20abc", "abc", "2_0", 20.7, true, [ 20 ], [], { a: 1 } ].each do |value|
      %i[current_level target_level current_ascension_rank target_ascension_rank].each do |name|
        post_plan WEAPON.merge(name => value)

        assert_equal [ 422, { "errors" => [ "#{name} must be a whole number." ] } ], answer, "#{name}: #{value.inspect}"
      end
    end
    post_plan RESONATOR.merge(basic_attack_target: "3abc", intro_skill_node_2: "yes")

    assert_equal [ 422, { "errors" => [ "basic_attack_target must be a whole number.", "intro_skill_node_2 must be a whole number." ] } ], answer
    assert_empty @user.plans
  end

  test "a level far out of range is a 422" do
    [ 2**64 - 1, -(2**64 - 1), 1e300, "9" * 2_000 ].each do |value|
      post_plan WEAPON.merge(target_level: value)

      assert_response :unprocessable_entity, value.inspect
    end
  end

  test "a value over 2,000 bytes, with a null byte or beyond 64 bits is a 400 and saves nothing" do
    [ "x" * 2_001, "20\u0000", 2**64, -(2**64) - 1, [ "\u0000" ], { a: 2**64 } ].each do |value|
      WEAPON.each_key do |name|
        post_plan WEAPON.merge(name => value)

        assert_unreadable
      end
      patch api_v1_profile_path, params: { sol3_phase: value }.to_json, headers: json_headers
      assert_unreadable
    end
    %w[reconciliation waveplate-summary].each do |action|
      get "/api/v1/plans/%00/#{action}", headers: @headers
      assert_unreadable
    end
    assert_empty @user.plans
    assert_equal 5, @user.reload.sol3_phase
  end

  test "numbers too big for JSON readers are a 422" do
    post api_v1_plans_path, params: WEAPON.to_json.sub('"target_level":20', '"target_level":1e400'), headers: json_headers
    assert_response :unprocessable_entity

    patch api_v1_profile_path, params: '{"sol3_phase":1e400}', headers: json_headers
    assert_response :unprocessable_entity
  end

  test "every way of writing a whole number that worked still works" do
    [ 20, "20", " 20 ", "+20", "020", 20.0 ].each do |value|
      post_plan WEAPON.merge(target_level: value)

      assert_response :created, value.inspect
      assert_equal 20, response.parsed_body["configuration"]["target_level"]
      Plan.where(user: @user).destroy_all
    end
  end

  test "left out or blank levels still use the defaults" do
    [ WEAPON.slice(:subject_type, :subject_name), WEAPON.merge(current_level: nil, target_level: "", current_ascension_rank: nil, target_ascension_rank: "") ].each do |params|
      post_plan params

      assert_response :created
      assert_equal({ "current_level" => 1, "target_level" => 90, "current_ascension_rank" => 0, "target_ascension_rank" => 6 }, response.parsed_body["configuration"])
      Plan.where(user: @user).destroy_all
    end
  end

  test "Forte nodes still take 0, 1, true and false" do
    { 1 => true, "1" => true, true => true, 0 => false, "0" => false, false => false }.each do |value, expected|
      post_plan RESONATOR.merge(basic_attack_node_1: value)

      assert_response :created, value.inspect
      assert_equal expected, response.parsed_body.dig("configuration", "forte_node_upgrades", "basic_attack", "stat_bonus_tier_1"), value.inspect
      Plan.where(user: @user).destroy_all
    end
  end

  test "Forte nodes sent as the text true or false count the node's cost or not" do
    [ true, false ].each do |as_form|
      costs = %w[1 0 true false].to_h do |value|
        params = RESONATOR.merge(basic_attack_node_1: value)
        as_form ? post(api_v1_plans_path, params: params, headers: @headers) : post_plan(params)

        assert_response :created, value
        node = response.parsed_body.dig("configuration", "forte_node_upgrades", "basic_attack", "stat_bonus_tier_1")
        requirements = response.parsed_body["requirements"]
        Plan.where(user: @user).destroy_all
        [ value, [ node, requirements ] ]
      end

      assert_equal costs["1"], costs["true"]
      assert_equal costs["0"], costs["false"]
      assert_not_equal costs["true"], costs["false"]
    end
  end

  test "a level sent as true or false is a 422" do
    %w[true false].each do |value|
      post_plan RESONATOR.merge(target_level: value, basic_attack_target: value)

      assert_equal [ 422, { "errors" => [ "target_level must be a whole number.", "basic_attack_target must be a whole number." ] } ], answer, value
    end
  end

  test "a whole number written with a zero decimal still works" do
    [ "20.0", " +20.00 " ].each do |value|
      post_plan WEAPON.merge(target_level: value)

      assert_response :created, value
      assert_equal 20, response.parsed_body["configuration"]["target_level"]
      Plan.where(user: @user).destroy_all
    end
    patch api_v1_profile_path, params: { sol3_phase: "3.0" }, headers: @headers
    assert_equal [ 200, { "sol3_phase" => 3 } ], answer

    [ "20.7", "20.01", "20abc", "20.", ".0", "20.0.0", "20.0abc" ].each do |value|
      post_plan WEAPON.merge(target_level: value)

      assert_equal [ 422, { "errors" => [ "target_level must be a whole number." ] } ], answer, value
    end
  end

  # Only PATCH: on POST, Rack::MethodOverride reads the body before any controller does.
  test "multipart bodies over Rack's limits are a 400 with a JSON body" do
    long = "x" * 300
    parts = 200.times.map { |i| "--x\r\nContent-Disposition: form-data; name=\"f#{i}\"; filename=\"f\"\r\n\r\na\r\n" }.join + "--x--\r\n"
    { long => "--#{long}--\r\n", "x" => parts }.each do |boundary, body|
      patch api_v1_profile_path, params: body, headers: @headers.merge("Content-Type" => "multipart/form-data; boundary=#{boundary}")

      assert_unreadable
    end
  end

  test "form-encoded requests still work" do
    post api_v1_plans_path, params: WEAPON, headers: @headers
    assert_response :created

    patch api_v1_profile_path, params: { sol3_phase: 4 }, headers: @headers
    assert_equal [ 200, { "sol3_phase" => 4 } ], answer
  end

  test "sol3_phase must be a whole number" do
    (NOT_WHOLE + [ nil ]).each do |value|
      patch api_v1_profile_path, params: { sol3_phase: value }.to_json, headers: json_headers

      assert_equal [ 422, { "error" => "sol3_phase must be an integer between 1 and 8" } ], answer, value.inspect
    end
    assert_equal 5, @user.reload.sol3_phase
  end

  test "sol3_phase takes a number or a number as text" do
    [ 3, "3", 3.0, " 3 " ].each do |value|
      patch api_v1_profile_path, params: { sol3_phase: value }.to_json, headers: json_headers

      assert_equal [ 200, { "sol3_phase" => 3 } ], answer, value.inspect
    end
  end

  test "a body that is not valid JSON is a 400" do
    [ "{", "[" * 200 + "]" * 200, "{\"a\": NaN}" ].each do |body|
      each_write(body, json_headers) { assert_equal [ 400, { "error" => "Request body is not valid JSON" } ], answer, body.first(20) }
    end
  end

  test "JSON that is not an object is a 422" do
    [ "", "[1]", "5", "null", "\"text\"" ].each do |body|
      each_write(body, json_headers) { assert_response :unprocessable_entity, body }
    end
  end

  test "text that is not UTF-8 is a 400 with a JSON body" do
    [ "{\"subject_name\":\"\xFF\"}", "{\"\xFF\":1}", "{\"a\":[{\"\xFF\":1}]}" ].each do |body|
      each_write(body, json_headers) { assert_unreadable }
    end
    [ "subject_name=%FF", "%FF=1", "a[%FF]=1" ].each do |body|
      each_write(body, form_headers) { assert_unreadable }
      get "#{api_v1_plans_path}?#{body}", headers: @headers
      assert_unreadable
    end
  end

  test "parameters that cannot be read are a 400 with a JSON body" do
    [ "a=1&a[b]=2", "a=%zz", "a#{"[b]" * 200}=1" ].each do |body|
      each_write(body, form_headers) { assert_unreadable }
    end
    each_write("garbage", @headers.merge("Content-Type" => "multipart/form-data; boundary=x")) { assert_unreadable }
  end

  test "a Content-Type or Accept that is not a media type is a 406 with a JSON body" do
    expected = [ 406, { "error" => "Invalid Content-Type or Accept header" } ]

    each_write("{}", @headers.merge("Content-Type" => "foo;;;/")) { assert_equal expected, answer }
    get api_v1_plans_path, headers: @headers.merge("Accept" => "foo bar;;")
    assert_equal expected, answer
  end

  test "plan ids that match nothing are a 404" do
    %w[abc 0 -1 99999999999999999999999].each do |id|
      %w[reconciliation waveplate-summary].each do |action|
        get "/api/v1/plans/#{id}/#{action}", headers: @headers

        assert_equal [ 404, { "error" => "Record not found" } ], answer, "#{id}/#{action}"
      end
    end
  end

  test "a broken Authorization header is a 401" do
    [ "Bearer", "Token", "Token =", "Token a=b", "Token token=a, x", "Basic abc", "Bearer \xFF".b, "" ].each do |value|
      get api_v1_plans_path, headers: { "Authorization" => value }

      assert_equal [ 401, { "error" => "Unauthorized" } ], answer, value.inspect
    end
  end

  private

  def json_headers = @headers.merge("Content-Type" => "application/json")

  def form_headers = @headers.merge("Content-Type" => "application/x-www-form-urlencoded")

  def post_plan(params)
    post api_v1_plans_path, params: params.to_json, headers: json_headers
  end

  def each_write(body, headers)
    post api_v1_plans_path, params: body, headers: headers
    yield
    patch api_v1_profile_path, params: body, headers: headers
    yield
  end

  def assert_unreadable
    assert_equal [ 400, { "error" => "Invalid request parameters" } ], answer
  end

  def answer
    assert_equal "application/json", response.media_type
    [ response.status, JSON.parse(response.body) ]
  end
end
