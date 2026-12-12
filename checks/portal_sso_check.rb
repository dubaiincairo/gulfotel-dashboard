# Checks for patches/gulfotel_portal_sso.rb. Run in the dashboard container (a separate process; every
# database change is rolled back, Redis keys expire on their own):
#   bundle exec rails runner checks/portal_sso_check.rb
# Uses a throwaway key, never the real one.
key = SecureRandom.random_bytes(32)
GulfotelPortalSso.instance_variable_set(:@keys, { 'k1' => key })
GulfotelPortalSso.instance_variable_set(:@keys_at, Time.current)
now = Time.now.to_i
mk = lambda do |over = {}, k = key, alg = 'HS256'|
  c = { 'iss' => 'https://my.gulfotel.online', 'aud' => GulfotelPortalSso.audience, 'sub' => 'u-sso-test-1',
        'co' => 'co-sso-test-1', 'cn' => 'فندق تجربة', 'nm' => 'تجربة', 'em' => 'sso-test@example.invalid',
        'rl' => 'owner', 'stf' => false, 'act' => 'enter', 'jti' => SecureRandom.uuid,
        'iat' => now, 'nbf' => now, 'exp' => now + 60 }.merge(over)
  JWT.encode(c, k, alg, { kid: 'k1' })
end
v = ->(t) { GulfotelPortalSso.verify(t) }
checks = {}
checks['good ticket'] = !v.(mk.()).nil?
checks['wrong audience refused'] = v.(mk.('aud' => 'x.example')).nil?
checks['wrong issuer refused'] = v.(mk.('iss' => 'https://evil.example')).nil?
checks['expired refused'] = v.(mk.('iat' => now - 300, 'nbf' => now - 300, 'exp' => now - 200)).nil?
checks['too long-lived refused'] = v.(mk.('exp' => now + 600)).nil?
checks['bad signature refused'] = v.(mk.({}, SecureRandom.random_bytes(32))).nil?
checks['alg none refused'] = v.(JWT.encode({ 'sub' => 'x' }, nil, 'none')).nil?
checks['wrong act refused'] = v.(mk.('act' => 'other')).nil?
checks['no email refused'] = v.(mk.('em' => '')).nil?
jti = SecureRandom.uuid
checks['first use ok'] = GulfotelPortalSso.first_use?(jti) == true
checks['replay refused'] = GulfotelPortalSso.first_use?(jti) == false
before = [Account.count, User.count, AccountUser.count]
ActiveRecord::Base.transaction do
  c = v.(mk.())
  a = GulfotelPortalSso.account_for(c)
  u = GulfotelPortalSso.user_for(c)
  GulfotelPortalSso.membership!(a, u, c)
  checks['account created and linked'] = a.persisted? && a.custom_attributes['gulfotel_company_id'] == 'co-sso-test-1'
  checks['user created, confirmed'] = u.persisted? && u.confirmed_at.present?
  checks['owner -> administrator'] = AccountUser.find_by(account_id: a.id, user_id: u.id).administrator?
  checks['same account next time'] = GulfotelPortalSso.account_for(c).id == a.id
  checks['same user next time'] = GulfotelPortalSso.user_for(c).id == u.id
  c2 = v.(mk.('rl' => 'member'))
  GulfotelPortalSso.membership!(a, GulfotelPortalSso.user_for(c2), c2)
  checks['member -> agent'] = AccountUser.find_by(account_id: a.id, user_id: u.id).agent?
  checks['other company cannot take this account'] = GulfotelPortalSso.account_for(v.(mk.('co' => 'co-other', 'acc' => a.id))).nil?
  checks['other portal user cannot take this user'] = GulfotelPortalSso.user_for(v.(mk.('sub' => 'u-other'))).nil?
  sa = SuperAdmin.first
  checks['super admin only via staff ticket'] = sa.nil? || GulfotelPortalSso.user_for(v.(mk.('em' => sa.email, 'sub' => 'u-sa-test'))).nil?
  checks['one-time login link'] = u.generate_sso_link.include?('/app/login?email=') && u.generate_sso_link.include?('sso_auth_token=')
  raise ActiveRecord::Rollback
end
checks['nothing left behind'] = [Account.count, User.count, AccountUser.count] == before
checks.each { |name, ok| puts "#{ok ? 'ok  ' : 'FAIL'} #{name}" }
puts "#{checks.values.count(true)}/#{checks.size} passed"
