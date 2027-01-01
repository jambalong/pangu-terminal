require "application_system_test_case"

class SignOutEverywhereTest < ApplicationSystemTestCase
  test "signing out everywhere on one device signs the other one out too" do
    user = User.create!(email: "devices@example.com", password: "password123", display_name: "devices")
    using_session("phone") { sign_in_as(user) }
    sign_in_as(user)

    visit edit_user_registration_path
    assert_no_axe_violations
    accept_confirm { click_button "Sign out everywhere" }
    assert_text "You are signed out on every device."

    using_session("phone") do
      visit edit_user_registration_path
      assert_current_path new_user_session_path
    end
  end
end
