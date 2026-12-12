# frozen_string_literal: true

# Gulfotel: GET /gulfotel/sso/enter, the way in from the portal (my.gulfotel.online).
# The ticket checks and account/user lookups live in GulfotelPortalSso (config/initializers/gulfotel_portal_sso.rb).
# Copied into app/controllers by rebrand.rb, so Rails autoloads it after boot like its own controllers.
class GulfotelPortalSsoController < ActionController::Base
  def enter
    response.headers['Cache-Control'] = 'no-store'
    response.headers['Referrer-Policy'] = 'no-referrer'
    return back_to_portal if GulfotelPortalSso.throttled?(request.remote_ip)

    claims = GulfotelPortalSso.verify(params[:t].to_s)
    return back_to_portal unless claims && GulfotelPortalSso.first_use?(claims['jti'])

    user = nil
    ActiveRecord::Base.transaction do
      account = GulfotelPortalSso.account_for(claims)
      user = GulfotelPortalSso.user_for(claims) if account
      raise ActiveRecord::Rollback unless account && user

      GulfotelPortalSso.membership!(account, user, claims)
    end
    return back_to_portal unless user&.persisted?

    sign_in_super_admin_console(user, claims)
    redirect_to user.generate_sso_link, allow_other_host: true
  rescue StandardError => e
    Rails.logger.warn("[gulfotel-sso] sign-in from the portal failed: #{e.class}")
    back_to_portal
  end

  private

  # The super admin console (/super_admin) has no sign-in page of its own any more: Gulfotel staff who
  # enter as the installation's super admin are signed in to it on the same trip from the portal.
  def sign_in_super_admin_console(user, claims)
    return unless user.type == 'SuperAdmin' && claims['stf'] == true

    sign_in(:super_admin, SuperAdmin.find(user.id))
  rescue StandardError => e
    Rails.logger.warn("[gulfotel-sso] super admin console sign-in skipped: #{e.class}")
  end

  def back_to_portal
    redirect_to "#{GulfotelPortalSso::PORTAL}/?notice=sso-failed", allow_other_host: true
  end
end
