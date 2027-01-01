require "test_helper"

class UserSessionsControllerTest < ActionDispatch::IntegrationTest
  include OauthTestHelper

  setup do
    @user = User.new(display_name: "everywhere", sol3_phase: 5)
    @user.identities.build(provider: "discord", uid: "everywhere-1")
    @user.save!
    mock_oauth(:discord, uid: "everywhere-1")
  end

  test "ends the sessions of every device, and signing in again works" do
    phone, laptop = Array.new(2) { open_session.tap { |device| device.extend(OauthTestHelper).sign_in_via_oauth(:discord) } }
    [ phone, laptop ].each { |device| assert signed_in?(device) }

    laptop.delete user_sessions_path
    laptop.assert_redirected_to root_path
    assert_equal "You are signed out on every device.", laptop.flash[:notice]

    [ phone, laptop ].each { |device| assert_not signed_in?(device) }
    phone.sign_in_via_oauth(:discord)
    assert signed_in?(phone)
  end

  test "a copied session cookie stops working" do
    sign_in_via_oauth(:discord)
    get edit_user_registration_path
    name = Rails.application.config.session_options.fetch(:key, "_pangu_terminal_session")
    copy = cookies[name]
    assert copy.present?

    delete user_sessions_path
    reset!
    cookies[name] = copy
    get edit_user_registration_path

    assert_redirected_to new_user_session_path
  end

  # Saving settings loads the account twice; the session may not take a newer version in between.
  test "a settings save under way at that moment does not keep its session" do
    sign_in_via_oauth(:discord)
    user = @user
    update = User.instance_method(:update)
    User.define_method(:update) { |*args| User.find(user.id).end_all_sessions; reload; update.bind_call(self, *args) }
    patch update_user_registration_path, params: { user: { display_name: "still-here" } }
    User.remove_method(:update)

    get edit_user_registration_path
    assert_redirected_to new_user_session_path
  ensure
    User.remove_method(:update) if User.instance_methods(false).include?(:update)
  end

  test "other accounts stay signed in and API keys keep working" do
    mock_oauth(:github, uid: "someone-else")
    token = @user.api_keys.create!(name: "script").raw_token
    device = open_session
    device.extend(OauthTestHelper).sign_in_via_oauth(:github)
    sign_in_via_oauth(:discord)

    delete user_sessions_path

    assert signed_in?(device)
    get api_v1_profile_path, headers: { "Authorization" => "Bearer #{token}" }
    assert_response :ok
  end

  test "someone who is not signed in is sent to sign in" do
    delete user_sessions_path

    assert_redirected_to new_user_session_path
  end

  private

  def signed_in?(device)
    device.get edit_user_registration_path
    device.response.status == 200
  end
end
