class ApplicationController < ActionController::Base
  include CurrentPlayer

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  # After the action, so a returning guest is marked as seen before the cleanup looks.
  after_action :start_guest_cleanup, if: -> { Rails.configuration.x.guest_cleanup }
  before_action :configure_permitted_parameters, if: :devise_controller?

  # A Devise helper that runs after successful login/signup
  def after_sign_in_path_for(resource)
    claim_guest_data(resource)
    authenticated_root_path
  end

  def after_sign_out_path_for(resource)
    root_path
  end

  def configure_permitted_parameters
    # Replaces Devise's defaults (email, password...): with no password sign-in,
    # the only account fields a person can change are these two.
    devise_parameter_sanitizer.permit(:account_update) { |user| user.permit(:sol3_phase, :display_name) }
  end

  private

  def start_guest_cleanup = GuestDataCleanupJob.enqueue_daily

  def claim_guest_data(user)
    token = cookies[:guest_token]

    if Guest.valid_token?(token)
      result = GuestDataClaim.call(user: user, guest: Guest.new(token: token, sol3_phase: cookies[:guest_sol3_phase]))
      if result[:inventory] == :kept_account
        flash[:notice] = [ flash[:notice], "Your account already has an inventory, so the one you entered as a guest was not used." ].compact.join(" ")
      end
    end

    cookies.delete(:guest_token)
    cookies.delete(:guest_sol3_phase)
  rescue => e
    # Signing in must not depend on this. The cookie stays, so the next sign-in tries again.
    logger.error("Guest data claim failed: #{e.class} #{e.message.to_s.truncate(200)}")
    user.reload
    flash[:alert] = "You are signed in, but what you entered as a guest could not be moved. Sign out and in again to retry."
  end
end
