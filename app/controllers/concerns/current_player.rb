# Whoever is using the app: the signed-in User, or a Guest known by a cookie.
# Use `current_player` for plans, inventory and SOL3 phase; use `current_user`
# only for what needs an account (settings, API keys, the Farming Advisor).
module CurrentPlayer
  extend ActiveSupport::Concern

  included do
    helper_method :current_player
    before_action :note_returning_guest
  end

  private

  def current_player
    current_user || current_guest
  end

  # Gives the visitor a token when they have none (or an unusable one).
  def current_guest
    @current_guest ||= begin
      set_guest_cookie(:guest_token, SecureRandom.uuid) unless Guest.valid_token?(cookies[:guest_token])
      Guest.new(token: cookies[:guest_token], sol3_phase: cookies[:guest_sol3_phase]).tap { |guest| note_visit(guest) }
    end
  end

  # JavaScript has no use for these. Production marks every cookie Secure (force_ssl).
  def set_guest_cookie(name, value)
    cookies.permanent[name] = { value: value, httponly: true }
  end

  def set_guest_token
    @guest_token = current_guest.token unless user_signed_in?
  end

  # Any page counts as a visit, but only pages that need a guest create one.
  def note_returning_guest
    current_guest if !user_signed_in? && Guest.valid_token?(cookies[:guest_token])
  end

  # At most one write a day per browser session; see GuestDataPruner.
  def note_visit(guest)
    today = Date.current.iso8601
    return if user_signed_in? || session[:guest_seen_on] == today

    guest.touch
    # Sent again with the same value, so cookies from before HttpOnly get it too.
    set_guest_cookie(:guest_token, guest.token)
    set_guest_cookie(:guest_sol3_phase, guest.sol3_phase) if guest.sol3_phase
    session[:guest_seen_on] = today
  end
end
