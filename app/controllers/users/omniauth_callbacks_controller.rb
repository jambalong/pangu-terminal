class Users::OmniauthCallbacksController < Devise::OmniauthCallbacksController
  def google_oauth2 = handle_auth
  def discord = handle_auth
  def github = handle_auth

  def failure
    redirect_to(user_signed_in? ? edit_user_registration_path : new_user_session_path,
                alert: "Sign-in with that provider did not complete. Please try again.")
  end

  private

  def handle_auth
    auth = request.env["omniauth.auth"]
    return failure if auth.blank? || auth.uid.blank?

    if user_signed_in?
      link_identity(auth)
    else
      sign_in_with(auth)
    end
  end

  # Only ever links to the signed-in user. Never matches an existing account by
  # email, which would allow account takeover through an unverified provider email.
  def link_identity(auth)
    identity = Identity.find_by(provider: auth.provider, uid: auth.uid.to_s)

    if identity.nil?
      current_user.identities.create!(provider: auth.provider, uid: auth.uid.to_s)
      redirect_to edit_user_registration_path, notice: "#{OauthProviders.label(auth.provider)} linked."
    elsif identity.user_id == current_user.id
      redirect_to edit_user_registration_path, notice: "#{OauthProviders.label(auth.provider)} is already linked."
    else
      redirect_to edit_user_registration_path,
                  alert: "That #{OauthProviders.label(auth.provider)} account is already linked to another Pangu Terminal account."
    end
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    redirect_to edit_user_registration_path, alert: "Could not link that account. Please try again."
  end

  def sign_in_with(auth)
    identity = Identity.find_by(provider: auth.provider, uid: auth.uid.to_s)
    new_account = identity.nil?
    user = identity&.user || create_user_from(auth)
    return failure unless user

    user.update(display_name: User.generate_display_name) if user.display_name.blank?
    if new_account
      flash[:notice] = "Welcome! You are signed in as #{user.display_name}. You can change that name in Account Settings."
    elsif is_navigational_format?
      set_flash_message(:notice, :success, kind: OauthProviders.label(auth.provider))
    end
    claim_guest_data(user)
    sign_in_and_redirect user, event: :authentication
  end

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

  def create_user_from(auth)
    user = User.new(display_name: User.generate_display_name)
    user.identities.build(provider: auth.provider, uid: auth.uid.to_s)
    user.save ? user : nil
  rescue ActiveRecord::RecordNotUnique
    # A concurrent callback created the same identity first.
    Identity.find_by(provider: auth.provider, uid: auth.uid.to_s)&.user
  end
end
