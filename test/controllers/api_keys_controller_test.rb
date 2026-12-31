require "test_helper"

class ApiKeysControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "api_keys@example.com", password: "password123")
  end

  test "unauthenticated user is redirected to sign in" do
    post api_keys_path, params: { name: "My Key" }
    assert_redirected_to new_user_session_path
  end

  test "creates api key and redirects" do
    sign_in @user

    assert_difference "ApiKey.count", 1 do
      post api_keys_path, params: { name: "My Key" }
    end

    assert_redirected_to "#{edit_user_registration_path}#api-keys"
  end

  test "sets flash with generated token on create" do
    sign_in @user
    post api_keys_path, params: { name: "My Key" }

    assert flash[:api_token].present?
    assert_equal 'API Key "My Key" generated successfully.', flash[:notice]
  end

  test "does not create api key without name" do
    sign_in @user

    assert_no_difference "ApiKey.count" do
      post api_keys_path, params: { name: "" }
    end

    assert flash[:alert].present?
  end

  test "destroys api key and redirects" do
    sign_in @user
    api_key = @user.api_keys.create!(name: "My Key")

    assert_difference "ApiKey.count", -1 do
      delete api_key_path(api_key)
    end

    assert_redirected_to "#{edit_user_registration_path}#api-keys"
  end

  test "sets flash notice on destroy" do
    sign_in @user
    api_key = @user.api_keys.create!(name: "My Key")

    delete api_key_path(api_key)

    assert_equal 'API Key "My Key" revoked successfully.', flash[:notice]
  end

  test "cannot destroy another user's api key" do
    other_user = User.create!(email: "api_keys_other@example.com", password: "password123")
    other_key = other_user.api_keys.create!(name: "Other Key")

    sign_in @user

    assert_no_difference "ApiKey.count" do
      delete api_key_path(other_key)
    end

    assert_response :not_found
  end

  test "a key is read only unless Read and write is chosen" do
    sign_in @user

    post api_keys_path, params: { name: "Reader", access: "read" }
    post api_keys_path, params: { name: "Writer", access: "write" }

    assert_equal [ [ "Reader", false ], [ "Writer", true ] ], @user.api_keys.order(:id).pluck(:name, :can_write)
  end

  test "anything but the exact write choice makes a read only key" do
    sign_in @user

    [ nil, "", "WRITE", "write ", "true", "1", [ "write" ], { a: "write" } ].each do |access|
      post api_keys_path, params: { name: "Key", access: access }
      post api_keys_path, params: { name: "Key", can_write: "1", api_key: { can_write: true } }

      assert_equal [ false, false ], ApiKey.where(user: @user).pluck(:can_write), access.inspect
      ApiKey.where(user: @user).destroy_all
    end
  end

  test "settings offers both choices with Read only selected and labels each key" do
    sign_in @user
    @user.api_keys.create!(name: "Reader")
    @user.api_keys.create!(name: "Writer", can_write: true)

    get edit_user_registration_path

    assert_select "fieldset legend", "What this key can do"
    assert_select "label", text: /Read only/ do
      assert_select "input[type=radio][name=access][value=read][checked]"
    end
    assert_select "label", text: /Read and write/ do
      assert_select "input[type=radio][name=access][value=write]:not([checked])"
    end
    assert_select "input[name=name][aria-label=?]", "Key name"
    assert_equal [ "Read only", "Read and write" ], css_select(".api-key-row .api-key-access").map { |node| node.text.strip }
  end

  test "settings lists keys oldest first" do
    sign_in @user
    # Added newest first, so the table's own order is the wrong one.
    { "Third" => 1, "Second" => 2, "First" => 3 }.each { |name, days| @user.api_keys.create!(name: name, created_at: days.days.ago) }

    get edit_user_registration_path

    assert_equal %w[First Second Third], css_select(".api-key-row .api-key-name").map { |node| node.text.strip }
  end
end
