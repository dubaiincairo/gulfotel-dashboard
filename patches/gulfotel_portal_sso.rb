# frozen_string_literal: true

# Gulfotel: sign-in from the portal (my.gulfotel.online), the only sign-in page clients use.
#
# The portal's /go/midyaf sends the person to GET /gulfotel/sso/enter?t=<ticket>. The ticket is an
# HS256 JWT, valid at most 120 seconds and only once:
#   iss https://my.gulfotel.online, aud <this host>, sub portal user id, co portal company id,
#   cn company name, nm person name, em email, rl owner|admin|member, stf true for Gulfotel staff,
#   acc optional account id staff stored for the company, act "enter", jti, iat/nbf/exp, kid in the header.
# The key is HKDF-SHA256(portal SESSION_SECRET, salt "gulfotel-midyaf-sso", info kid), stored here in
# installation config GULFOTEL_PORTAL_SSO_KEYS ({"k1": "<base64>"}), written on the server, never printed.
#
# On a good ticket: the company's account (found by acc, then by custom_attributes.gulfotel_company_id,
# else created), the person's user (found by custom_attributes.gulfotel_user_id, then by email, else
# created with a random password nobody knows), the account membership with the portal role
# (owner/admin -> administrator, member -> agent), then Chatwoot's own one-time login link.
# Anything wrong -> back to the portal with ?notice=sso-failed. Nothing about the ticket is logged.
# Copied into config/initializers by rebrand.rb. Written against Chatwoot v4.19.0.
module GulfotelPortalSso
  PORTAL = ENV.fetch('GULFOTEL_PORTAL_URL', 'https://my.gulfotel.online').chomp('/')
  ISSUER = ENV.fetch('GULFOTEL_PORTAL_ISSUER', PORTAL)
  CONFIG_NAME = 'GULFOTEL_PORTAL_SSO_KEYS'
  MAX_AGE = 120
  LEEWAY = 5

  module_function

  def frontend
    ENV.fetch('FRONTEND_URL', 'https://app.gulfotel.online').chomp('/')
  end

  def audience
    URI.parse(frontend).host
  end

  # {kid => key bytes}, re-read every 5 minutes so a new key needs no restart.
  def keys
    if @keys.nil? || @keys_at < 5.minutes.ago
      @keys_at = Time.current
      raw = InstallationConfig.find_by(name: CONFIG_NAME)&.value
      raw = JSON.parse(raw) if raw.is_a?(String)
      @keys = (raw || {}).to_h.to_h { |kid, b64| [kid.to_s, Base64.strict_decode64(b64.to_s)] }
                         .select { |_, key| key.bytesize >= 32 }
    end
    @keys
  rescue StandardError
    @keys = {}
  end

  def verify(token)
    return nil if token.blank? || token.length > 4096

    _, header = JWT.decode(token, nil, false)
    key = keys[header['kid'].to_s]
    return nil unless key && header['alg'] == 'HS256'

    payload, = JWT.decode(token, key, true, algorithm: 'HS256', iss: ISSUER, verify_iss: true,
                                            aud: audience, verify_aud: true, verify_iat: true, leeway: LEEWAY)
    return nil unless payload['act'] == 'enter'
    return nil if %w[sub co jti em].any? { |k| payload[k].blank? }
    return nil unless payload['exp'].is_a?(Integer) && payload['iat'].is_a?(Integer)
    return nil if payload['exp'] - payload['iat'] > MAX_AGE
    return nil unless payload['em'].to_s.match?(/\A[^\s@]+@[^\s@]+\.[^\s@]+\z/)

    payload
  rescue JWT::DecodeError, ArgumentError
    nil
  end

  # Each ticket works once.
  def first_use?(jti)
    Redis::Alfred.set("gulfotel_sso_jti:#{Digest::SHA256.hexdigest(jti.to_s)}", 1, nx: true, ex: MAX_AGE + 60)
  end

  # At most 30 tries a minute from one address.
  def throttled?(ip)
    key = "gulfotel_sso_ip:#{ip}:#{Time.now.to_i / 60}"
    Redis::Alfred.with do |conn|
      n = conn.incr(key)
      conn.expire(key, 120) if n == 1
      n > 30
    end
  end

  def account_for(claims)
    co = claims['co'].to_s
    account = Account.find_by(id: claims['acc'].to_i) if claims['acc'].present?
    account ||= Account.where("custom_attributes ->> 'gulfotel_company_id' = ?", co).order(:id).first
    account ||= Account.create!(name: claims['cn'].presence || 'Hotel', locale: 'ar')
    attrs = (account.custom_attributes || {}).to_h
    linked = attrs['gulfotel_company_id']
    return nil if linked.present? && linked != co # this account belongs to another company

    account.update!(custom_attributes: attrs.merge('gulfotel_company_id' => co)) if linked.blank?
    account
  end

  def user_for(claims)
    sub = claims['sub'].to_s
    email = claims['em'].to_s.downcase.strip
    user = User.where("custom_attributes ->> 'gulfotel_user_id' = ?", sub).order(:id).first
    user ||= User.from_email(email)
    if user.nil?
      user = User.new(name: claims['nm'].presence || email.split('@').first, email: email,
                      password: "#{SecureRandom.base64(24)}aA1!", custom_attributes: { 'gulfotel_user_id' => sub })
      user.skip_confirmation!
      user.save!
    end
    # The installation's super admin only through a staff ticket.
    return nil if user.type == 'SuperAdmin' && claims['stf'] != true

    attrs = (user.custom_attributes || {}).to_h
    linked = attrs['gulfotel_user_id']
    return nil if linked.present? && linked != sub

    user.update!(custom_attributes: attrs.merge('gulfotel_user_id' => sub)) if linked.blank?
    user.update!(confirmed_at: Time.current) if user.confirmed_at.nil?
    user
  end

  def membership!(account, user, claims)
    role = %w[owner admin].include?(claims['rl']) ? :administrator : :agent
    account_user = AccountUser.find_or_initialize_by(account_id: account.id, user_id: user.id)
    account_user.role = role
    account_user.active_at = Time.current # open this hotel's account, not the last one used
    account_user.save!
  end
end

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

Rails.application.routes.prepend do
  get '/gulfotel/sso/enter', to: 'gulfotel_portal_sso#enter'

  # One sign-in page for every Gulfotel tool: the portal's (owner rule, 2026-12-12). Midyaf's own sign-in,
  # sign-up, confirmation and password pages, and the super admin console's sign-in, send people there.
  # The one-time link that /gulfotel/sso/enter hands out (/app/login?email=…&sso_auth_token=…) still opens.
  # In-app navigation to these pages is caught in the browser too (patches/head.html.erb).
  to_portal = redirect(status: 302) { |_params, _request| "#{GulfotelPortalSso::PORTAL}/" }
  get '/app/login', to: to_portal, constraints: ->(req) { req.query_parameters['sso_auth_token'].blank? }
  get '/app/login/sso', to: to_portal
  get '/app/auth', to: to_portal
  get '/app/auth/*rest', to: to_portal
  get '/super_admin/sign_in', to: to_portal
end
