require "test_helper"

class GuestCookieTest < ActionDispatch::IntegrationTest
  include OauthTestHelper

  def set_cookies = Array(response.headers["Set-Cookie"]).flatten

  test "guest cookies are hidden from JavaScript" do
    get authenticated_root_path
    assert_match(/httponly/i, set_cookies.grep(/\Aguest_token=/).first)

    patch guest_sol3_phase_path, params: { user: { sol3_phase: 5 } }
    assert_match(/httponly/i, set_cookies.grep(/\Aguest_sol3_phase=/).first)
  end

  test "an existing visitor keeps their data and gets the cookies again once a day, now hidden" do
    cookies[:guest_token] = "guest-returning"
    cookies[:guest_sol3_phase] = "5"
    Guest.new(token: "guest-returning").save_inventory(Material.first.id => 7)

    get root_path
    assert_match(/\Aguest_token=guest-returning;.*httponly/i, set_cookies.grep(/\Aguest_token=/).first)
    assert_match(/\Aguest_sol3_phase=5;.*httponly/i, set_cookies.grep(/\Aguest_sol3_phase=/).first)
    assert Guest.new(token: cookies[:guest_token]).owns_anything?

    get root_path
    assert_empty set_cookies.grep(/\Aguest_/)
  end

  test "a signed-in person gets no guest cookie and their plans hold no guest token" do
    user = User.create!(email: "cookieless@example.com", password: "password123", sol3_phase: 5)
    sign_in user
    post plans_path, params: { plan: { subject_type: "Weapon", subject_id: Weapon.first.id, target_level: 20, target_ascension_rank: 1 } }
    plan = user.plans.sole
    assert_nil plan.guest_token

    [ plans_path, new_plan_path, edit_plan_path(plan), plan_share_path(plan), plan_level_up_path(plan) ].each do |path|
      get path
      assert_response :ok, path
      assert cookies[:guest_token].blank?, path
    end
  end

  test "guest data moves only when a provider signs the person in" do
    user = User.new(display_name: "claimer")
    user.identities.build(provider: "discord", uid: "claim-1")
    user.save!
    mock_oauth(:discord, uid: "claim-1")
    sign_in_via_oauth(:discord)
    cookies[:guest_token] = "guest-planted"
    plan = PlanForm.new(subject_type: "Weapon", subject_id: Weapon.first.id).save(nil, "guest-planted")

    get new_user_session_path # already signed in, so it only redirects
    assert_redirected_to authenticated_root_path
    assert_nil plan.reload.user_id
  end
end
