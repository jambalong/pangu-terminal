require "test_helper"

class Api::V1::InventoryUpdateTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "inventory-write@example.com", password: "password123")
    @headers = { "Authorization" => "Bearer #{@user.api_keys.create!(name: "Writer", can_write: true).raw_token}" }
    @credit = Material.find_by!(name: "Shell Credit")
    @bud = Material.find_by!(name: "Cadence Bud")
    @seed = Material.find_by!(name: "Cadence Seed")
    @user.inventory_item_for(@seed).update!(quantity: 7)
    @user.inventory_item_for(@credit).update!(quantity: 1)
  end

  test "sets the named materials only and answers with the full inventory" do
    patch_inventory({ shell_credit: 120_000, cadence_bud: "12" })

    assert_response :ok
    assert_equal Material.all.map(&:snake_case_name).sort, response.parsed_body.keys.sort
    assert_equal [ 120_000, 12, 7 ], response.parsed_body.values_at("shell_credit", "cadence_bud", "cadence_seed")
    assert_equal({ @credit.id => 120_000, @bud.id => 12, @seed.id => 7 }, owned)

    patch_inventory({ shell_credit: 120_000, cadence_bud: "12" })
    assert_equal({ @credit.id => 120_000, @bud.id => 12, @seed.id => 7 }, owned, "sending it again changes nothing")
  end

  test "what GET returns can be sent back" do
    get api_v1_inventory_index_path, headers: @headers
    body = response.body

    patch api_v1_inventory_path, params: body, headers: json_headers

    assert_response :ok
    assert_equal JSON.parse(body), response.parsed_body
  end

  test "takes 0 and the highest quantity" do
    patch_inventory({ shell_credit: 2_000_000_000, cadence_seed: 0 })

    assert_response :ok
    assert_equal({ @credit.id => 2_000_000_000, @seed.id => 0 }, owned)
  end

  test "lists every problem and saves nothing" do
    patch_inventory({ shell_credit: 5, cadence_bud: -1, cadence_seed: nil, nope: 3, "Shell Credit": 4, inventory: { shell_credit: 2 } })

    assert_errors [
      "cadence_bud must be a whole number from 0 to 2000000000.",
      "cadence_seed must be a whole number from 0 to 2000000000.",
      "nope is not a material key.",
      "Shell Credit is not a material key.",
      "inventory is not a material key."
    ]
    assert_equal({ @credit.id => 1, @seed.id => 7 }, owned)
  end

  test "refuses every quantity that is not a whole number in range" do
    [ 2_000_000_001, 2**64 - 1, 1e300, 3.5, "3abc", "", " ", true, false, [ 1 ], [], { a: 1 } ].each do |value|
      patch_inventory({ shell_credit: value })

      assert_errors [ "shell_credit must be a whole number from 0 to 2000000000." ], value.inspect
    end
    patch api_v1_inventory_path, params: '{"shell_credit":1e400}', headers: json_headers
    assert_response :unprocessable_entity
    [ 2**64, "1\u0000", "1" * 2_001 ].each do |value|
      patch_inventory({ shell_credit: value })
      assert_response :bad_request, value.inspect.first(30)
    end
    assert_equal 1, owned[@credit.id]
  end

  test "an empty body or object names nothing to set" do
    [ "", "{}" ].each do |body|
      patch api_v1_inventory_path, params: body, headers: json_headers

      assert_errors [ "Name at least one material to set." ], body.inspect
    end
    patch api_v1_inventory_path, headers: @headers
    assert_errors [ "Name at least one material to set." ]
  end

  test "JSON that is not an object, and bodies that are not JSON, are a 422" do
    expected = [ "Send a JSON object of material keys and quantities, with Content-Type: application/json." ]

    [ "[1]", "[]", "5", "null", "true", "\"text\"", '{"_json":1}' ].each do |body|
      patch api_v1_inventory_path, params: body, headers: json_headers

      assert_errors expected, body
    end

    patch api_v1_inventory_path, params: { shell_credit: 5 }, headers: @headers
    assert_errors expected, "form"
    patch api_v1_inventory_path, params: '{"shell_credit":5}', headers: @headers.merge("Content-Type" => "text/plain")
    assert_errors expected, "text/plain"
    assert_equal 1, owned[@credit.id]
  end

  test "a name sent twice, bad JSON or unreadable input is a 400" do
    [ '{"shell_credit":2,"shell_credit":3}', "{", "{\"\xFF\":1}" ].each do |body|
      patch api_v1_inventory_path, params: body, headers: json_headers

      assert_response :bad_request, body.inspect
      assert response.parsed_body["error"].present?
    end
    patch api_v1_inventory_path, params: "a=1&a[b]=2", headers: @headers.merge("Content-Type" => "application/x-www-form-urlencoded")
    assert_response :bad_request
    assert_equal 1, owned[@credit.id]
  end

  test "only the body counts, and only the key's owner changes" do
    other = User.create!(email: "inventory-write-other@example.com", password: "password123")

    patch "#{api_v1_inventory_path}?cadence_bud=99&user_id=#{other.id}", params: { shell_credit: 50 }.to_json, headers: json_headers

    assert_response :ok
    assert_equal({ @credit.id => 50, @seed.id => 7 }, owned)
    assert_empty other.inventory_items.where("quantity > 0")
  end

  private

  def json_headers = @headers.merge("Content-Type" => "application/json")

  def patch_inventory(body)
    patch api_v1_inventory_path, params: body.to_json, headers: json_headers
  end

  def assert_errors(errors, message = nil)
    assert_equal [ 422, { "errors" => errors } ], [ response.status, response.parsed_body ], message
  end

  def owned
    @user.inventory_items.where("quantity > 0").or(@user.inventory_items.where(material: [ @credit, @bud, @seed ])).pluck(:material_id, :quantity).to_h
  end
end
