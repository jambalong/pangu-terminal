require "test_helper"

class Sol3PhasesControllerTest < ActionDispatch::IntegrationTest
  test "a guest's phase is remembered" do
    patch guest_sol3_phase_path, params: { user: { sol3_phase: "6" } }
    assert_redirected_to authenticated_root_path

    get authenticated_root_path
    assert_select "select#user_sol3_phase option[selected][value='6']"
  end

  test "anything else is refused and keeps the old phase" do
    patch guest_sol3_phase_path, params: { user: { sol3_phase: "6" } }
    [ { user: { sol3_phase: "9" } }, { user: "x" }, {} ].each do |params|
      patch guest_sol3_phase_path, params: params
      assert_equal "Choose a SOL3 phase from the list.", flash[:alert]
    end
    assert_equal "6", cookies[:guest_sol3_phase]
  end
end
