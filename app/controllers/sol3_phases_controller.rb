# Sets a guest's SOL3 phase, kept in a cookie. Accounts save theirs in Settings.
class Sol3PhasesController < ApplicationController
  def update
    phase = params[:user].is_a?(ActionController::Parameters) ? params[:user][:sol3_phase] : nil
    guest = Guest.new(token: current_guest.token, sol3_phase: phase)

    if guest.sol3_phase
      cookies.permanent[:guest_sol3_phase] = guest.sol3_phase
      redirect_to authenticated_root_path, notice: "SOL3 phase saved."
    else
      redirect_to authenticated_root_path, alert: "Choose a SOL3 phase from the list."
    end
  end
end
