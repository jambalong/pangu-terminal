# Account settings and deletion. Accounts are created through OAuth, so the
# sign-up actions are not routed, and with no password there is nothing to
# confirm before changing a username or SOL3 phase.
class Users::RegistrationsController < Devise::RegistrationsController
  def edit
    no_store if flash[:api_token] # a new key is shown once
    super
  end

  protected

  def after_update_path_for(resource)
    account_update_params[:sol3_phase].present? ? authenticated_root_path : edit_user_registration_path
  end

  def update_resource(resource, params)
    resource.update(params)
  end

  # Devise signs the person in again after an update, for a changed password. There is
  # none here, and a new session value could outlive "Sign out everywhere".
  def bypass_sign_in(*) = nil
end
