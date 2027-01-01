class ApplicationController < ActionController::Base
  include ParamLimits # before CurrentPlayer, so it runs first
  include CurrentPlayer

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  # After the action, so a returning guest is marked as seen before the cleanup looks.
  after_action :start_guest_cleanup, if: -> { Rails.configuration.x.guest_cleanup }
  before_action :configure_permitted_parameters, if: :devise_controller?

  # A page asked for in a format it does not have, such as /app/inventory/import.json.
  rescue_from ActionView::MissingTemplate do |error|
    raise error if request.format&.html?

    head :not_acceptable
  end

  def after_sign_in_path_for(_resource)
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
end
