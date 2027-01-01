# "Sign out everywhere": ends every session of the account, this one included.
class UserSessionsController < ApplicationController
  before_action :authenticate_user!

  def destroy
    current_user.end_all_sessions
    sign_out
    redirect_to root_path, status: :see_other, notice: "You are signed out on every device."
  end
end
