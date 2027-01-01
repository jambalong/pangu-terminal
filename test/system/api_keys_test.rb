require "application_system_test_case"

class ApiKeysTest < ApplicationSystemTestCase
  setup do
    @user = User.create!(email: "api-keys-system@example.com", password: "password123", sol3_phase: 3)
  end

  test "generate a read only key and a read and write key" do
    sign_in_as(@user)
    visit edit_user_registration_path
    assert_checked_field "Read only"

    fill_in "A unique name for this key", with: "Reader"
    click_button "Generate Key"
    assert_text 'API Key "Reader" generated successfully.'

    fill_in "A unique name for this key", with: "Writer"
    choose "Read and write"
    click_button "Generate Key"
    assert_text 'API Key "Writer" generated successfully.'

    assert_selector ".api-key-row", text: /Reader\s+Read only/
    assert_selector ".api-key-row", text: /Writer\s+Read and write/
    assert_no_axe_violations
  end
end
