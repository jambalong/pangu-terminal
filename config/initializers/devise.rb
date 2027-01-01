# Sign-in is OAuth only. Every option not set here keeps Devise's default.
Devise.setup do |config|
  require "devise/orm/active_record"

  config.stretches = Rails.env.test? ? 1 : 12 # tests still create users with a password

  # A provider without credentials is not registered, so its routes answer 404 (see
  # 00_oauth_providers.rb). Tests register all of them with placeholders.
  OauthProviders::PROVIDERS.each do |provider, settings|
    options = settings[:scope].present? ? { scope: settings[:scope] } : {}
    if OauthProviders.configured?(provider)
      config.omniauth provider, ENV.fetch(settings[:id]), ENV.fetch(settings[:secret]), **options
    elsif Rails.env.test?
      config.omniauth provider, "test-id", "test-secret", **options
    end
  end

  # Turbo needs 422 for a form with errors and 303 for a redirect.
  config.responder.error_status = :unprocessable_entity
  config.responder.redirect_status = :see_other
end
