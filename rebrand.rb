# Gulfotel dashboard rebrand, applied on top of chatwoot/chatwoot (Community Edition, MIT).
# Runs inside the image build (see Dockerfile), on the original Chatwoot files.
#
# Goal: no user ever sees the name "Chatwoot", and Arabic pages are 100% Arabic and RTL.
#  1. Visible word "Chatwoot" -> the product's own name: "مضياف" in Arabic files, "Midyaf" in
#     other files (Gulfotel is the company: it appears as "بتقنية غلفوتيل / Powered by Gulfotel");
#     in ERB views the name follows the page language at runtime (GulfotelBrand.name).
#     Code names stay: ChatwootApp, Chatwoot.config, Chatwoot::X.
#  2. Missing Arabic translations are filled from ar-overrides/*.json (Chatwoot's own
#     Arabic is only ~half complete).
#  3. Arabic email templates (*.ar.liquid / *.ar.html.erb) from ar-mailers/ are added.
#  4. Server-rendered pages get dir="rtl" in Arabic; the setup page loses the
#     "subscribe to Chatwoot newsletters" box; no calls or links to Chatwoot Inc.
#  5. The "Powered by" strip in the chat widget / help center is removed.
# Chatwoot's LICENSE file stays in the image.
require "json"
require "yaml"
require "fileutils"

SRC = File.expand_path(__dir__)          # /tmp/gulfotel (copied in by the Dockerfile)
WORD = /(?<![\/.@\w:-])Chatwoot(?![\w\/:-])(?!\.\w)/
AR_FILE = %r{(^|/)ar(/|\.json\z|\.yml\z)|\.ar\.yml\z|\.ar\.(liquid|html\.erb)\z}
SPEC = %r{\.spec\.|\.story\.|/stories/|/fixtures/|__tests__|/specs?/}
HOME = "https://gulfotel.online"
def log(msg) = puts("rebrand: #{msg}")
def edit(path)
  return unless File.exist?(path)
  text = File.read(path, encoding: "UTF-8")
  out = yield(text.dup)
  File.write(path, out) if out != text
  out != text
end

# --- 2. Arabic translations (before renaming, so "Chatwoot" in old Arabic text is renamed too)
def set_path(hash, keys, value)
  last = keys.pop
  node = keys.reduce(hash) { |h, k| h[k] = {} unless h[k].is_a?(Hash); h[k] }
  node[last] = value
end
filled = 0
Dir[File.join(SRC, "ar-overrides", "*.json")].sort.each do |file|   # zz-*.json (hand fixes) last
  JSON.parse(File.read(file)).each do |target, pairs|
    next unless File.exist?(target)
    if target.end_with?(".yml")
      data = YAML.load_file(target)
      pairs.each { |key, val| set_path(data["ar"], key.split("."), val) }
      File.write(target, data.to_yaml(line_width: -1))
    else
      data = JSON.parse(File.read(target))
      pairs.each { |key, val| set_path(data, key.split("."), val) }
      File.write(target, JSON.pretty_generate(data) + "\n")
    end
    filled += pairs.size
  end
end
log "#{filled} Arabic translations filled"

# --- 3. Arabic email templates
mailers = 0
Dir.glob("**/*", base: File.join(SRC, "ar-mailers")).each do |rel|
  from = File.join(SRC, "ar-mailers", rel)
  next unless File.file?(from)
  FileUtils.mkdir_p(File.dirname(File.join("app/views", rel)))
  FileUtils.cp(from, File.join("app/views", rel))
  mailers += 1
end
log "#{mailers} Arabic email templates added"

# Email subjects written in the Ruby code: Arabic when the account language is Arabic.
subjects = 0
subj_file = File.join(SRC, "ar-subjects.json")
JSON.parse(File.read(subj_file)).each do |s|
  ok = edit(s["file"]) { |t| t.sub(s["literal"]) { "(GulfotelBrand.arabic? ? #{s['arabic']} : #{s['literal']})" } }
  subjects += 1 if ok
end if File.exist?(subj_file)
log "#{subjects} email subjects made bilingual"

# --- 1. The name
File.write("config/initializers/gulfotel_brand.rb", <<~RUBY)
  # Gulfotel: names in the current page language. The dashboard is the Gulfotel product
  # Midyaf (مضياف); Gulfotel is the company behind it ("بتقنية غلفوتيل" / "Powered by Gulfotel").
  module GulfotelBrand
    def self.arabic? = I18n.locale.to_s.start_with?("ar")
    def self.name = arabic? ? "مضياف" : "Midyaf"
    def self.company = arabic? ? "غلفوتيل" : "Gulfotel"
    def self.lang = arabic? ? "ar" : "en"
    def self.dir = arabic? ? "rtl" : "ltr"
  end
RUBY

files = Dir["config/locales/**/*.yml"] +
        Dir["app/javascript/**/i18n/locale/**/*.json"] +
        Dir["app/javascript/**/i18n/locale/*.json"] +
        Dir["app/views/**/*.{erb,liquid}"] +
        Dir["app/mailers/**/*.rb"]          # English email subjects
renamed = 0
files.uniq.each do |path|
  renamed += 1 if edit(path) do |t|
    if path.match?(AR_FILE)
      t.gsub(WORD, "مضياف")
    elsif path.end_with?(".erb")
      # inside Ruby code (<% ... %>) the literal becomes a call; in the HTML an output tag
      t = t.gsub(/<%.*?%>/m) { |code| code.gsub(/(['"])Chatwoot\1/, "GulfotelBrand.name") }
      t.gsub(WORD, "<%= GulfotelBrand.name %>")
    else
      t.gsub(WORD, "Midyaf")
    end
  end
end
log "#{renamed} file(s) renamed"

# --- 4. Pages, links and calls
%w[app/views/layouts/super_admin/application.html.erb app/views/super_admin/application/_standalone.html.erb].each do |f|
  edit(f) do |t|
    t.sub('<html lang="<%= I18n.locale %>"', '<html lang="<%= I18n.locale %>" dir="<%= GulfotelBrand.dir %>"')
     .gsub("SuperAdmin |", "<%= GulfotelBrand.arabic? ? 'لوحة المشرف' : 'Admin' %> |")
  end
end
%w[portal.html.erb portal.html+documentation.erb portal.html+plain.erb].each do |f|
  edit("app/views/layouts/#{f}") do |t|
    t.sub('<html lang="<%= html_lang_attribute(I18n.locale) %>"',
          '<html lang="<%= html_lang_attribute(I18n.locale) %>" dir="<%= GulfotelBrand.dir %>"')
  end
end
edit("app/views/installation/onboarding/index.html.erb") do |t|
  t.sub(%r{\n *<label[^\n]*for="subscribe_to_updates">.*?</label>\n}m, "\n")
end
edit("app/views/super_admin/application/_brand.html.erb") do |t|
  t.sub(%r{"https://github\.com/chatwoot/chatwoot/releases/tag/v#\{version\}"}, "super_admin_root_path")
   .sub('target: "_blank", rel: "noopener noreferrer",', "")
end
# Logo files by a new address, so no browser shows an old cached Chatwoot logo.
Dir["app/views/**/*.erb"].each do |f|
  edit(f) { |t| t.gsub(%r{/brand-assets/(logo(?:_dark|_thumbnail)?\.svg)(?!\?)}, '/brand-assets/\1?v=gulfotel') }
end
# Never contact Chatwoot Inc. (instance registration, pings, events, push relay).
edit("lib/chatwoot_hub.rb") do |t|
  t + <<~RUBY

    # Gulfotel: this installation never talks to Chatwoot's hub.
    class ChatwootHub
      class << self
        %i[sync_with_hub register_instance send_push send_push_with_response emit_event].each do |m|
          define_method(m) { |*_args, **_kw| nil }
        end
      end
    end
  RUBY
end
# Links to chatwoot.com in the shipped interface point to Gulfotel instead.
links = 0
(Dir["app/javascript/**/*.{js,vue,json}"] + Dir["app/views/**/*.{erb,liquid}"] + Dir["config/locales/**/*.yml"]).each do |f|
  next if f.match?(SPEC)
  links += 1 if edit(f) { |t| t.gsub(%r{https?://(?:www\.|help\.|status\.|testimonials\.cdn\.|hub\.2\.)?chatwoot\.com(?:/[^\s"'`<>)\\]*)?}, HOME) }
end
log "#{links} file(s) with chatwoot.com links repointed"

# Chat widget install code that hotels paste on their sites: Gulfotel names.
# The script still accepts the old names, so already-installed widgets keep working.
edit("app/models/channel/web_widget.rb") { |t| t.gsub("window.chatwootSDK.run(", "window.gulfotelSDK.run(") }
edit("app/javascript/entrypoints/sdk.js") do |t|
  t = t.sub("const chatwootSettings = window.chatwootSettings || {};",
            "const chatwootSettings = window.gulfotelSettings || window.chatwootSettings || {};")
  t = t.sub(/\n  window\.\$chatwoot = \{/, "\n  window.$gulfotel = window.$chatwoot = {")
  t.include?("window.gulfotelSDK") ? t : t + "\nwindow.gulfotelSDK = window.chatwootSDK;\n"
end
Dir["app/javascript/**/i18n/locale/**/*.json"].each do |f|
  edit(f) { |t| t.gsub("window.chatwootSettings", "window.gulfotelSettings") }
end
log "widget install code uses Gulfotel names"

branding = "app/javascript/shared/components/Branding.vue"
if edit(branding) { |t| t.sub('v-if="globalConfig.brandName && !disableBranding"', 'v-if="false"') }
  log "powered-by strip removed"
end

# --- 6. New-account page (/app/accounts/:id/onboarding): its pick lists are hard-coded English in
# Chatwoot's code, not translations. Arabic labels when the dashboard is in Arabic (values sent
# to the server stay the same), Arabic language and time-zone names, and Arabic preselected.
def must_edit(path, what)
  abort "rebrand: #{path} missing (#{what})" unless File.exist?(path)
  abort "rebrand: #{path}: #{what} not found" unless edit(path) { |t| yield t }
end
ONB = "app/javascript/dashboard/routes/dashboard/onboarding"
must_edit("#{ONB}/shared/constants.js", "Arabic labels") { |t| t + <<~'JS' }

  // Gulfotel: Arabic labels for the lists above (values unchanged).
  const GF_AR = {
    founder: 'المؤسس / الرئيس التنفيذي',
    product_manager: 'مدير المنتج',
    engineering: 'الهندسة والتقنية',
    support_lead: 'قائد فريق الدعم',
    marketing: 'التسويق',
    sales: 'المبيعات',
    other: 'أخرى',
    'Aerospace & Defense': 'الطيران والدفاع',
    'Agriculture & Food': 'الزراعة والغذاء',
    'Automotive & Transportation': 'السيارات والنقل',
    'Chemicals & Materials': 'الكيماويات والمواد',
    'Construction & Built Environment': 'البناء والتشييد',
    'Consumer Packaged Goods (CPG)': 'السلع الاستهلاكية',
    Education: 'التعليم',
    Entertainment: 'الترفيه',
    Finance: 'المالية والمصارف',
    'Government & Nonprofit': 'الجهات الحكومية وغير الربحية',
    Healthcare: 'الرعاية الصحية',
    'Hospitality & Tourism': 'الضيافة والسياحة',
    'Industrial & Energy': 'الصناعة والطاقة',
    'Legal & Compliance': 'القانون والامتثال',
    'Lifestyle & Leisure': 'أسلوب الحياة والاستجمام',
    'Logistics & Supply Chain': 'الخدمات اللوجستية وسلاسل الإمداد',
    'Luxury & Fashion': 'المنتجات الفاخرة والأزياء',
    'News & Media': 'الأخبار والإعلام',
    'Professional Services & Agencies': 'الخدمات المهنية والوكالات',
    'Real Estate & PropTech': 'العقارات وتقنياتها',
    'Retail & E-commerce': 'التجزئة والتجارة الإلكترونية',
    Sports: 'الرياضة',
    Technology: 'التقنية',
    Telecommunications: 'الاتصالات',
    Other: 'أخرى',
    google: 'بحث جوجل',
    reddit: 'ريديت',
    twitter: 'إكس (تويتر سابقًا)',
    linkedin: 'لينكدإن',
    friend: 'صديق أو زميل',
    blog: 'مدونة أو مقال',
    github: 'جيت هب',
  };

  // Hotels first: "Hospitality & Tourism" leads the industry list.
  export const gfArabicOptions = opts => {
    const out = opts.map(o => ({ ...o, label: GF_AR[o.value] ?? o.label }));
    const i = out.findIndex(o => o.value === 'Hospitality & Tourism');
    if (i > 0) out.unshift(out.splice(i, 1)[0]);
    return out;
  };

  export const gfArabicLanguage = (code, fallback) => {
    try {
      return (
        new Intl.DisplayNames(['ar'], { type: 'language' }).of(
          String(code).replace('_', '-')
        ) || fallback
      );
    } catch {
      return fallback;
    }
  };

  const GF_TZ_AR = {
    'Asia/Riyadh': 'الرياض',
    'Asia/Dubai': 'دبي',
    'Asia/Kuwait': 'الكويت',
    'Asia/Qatar': 'الدوحة',
    'Asia/Bahrain': 'البحرين',
    'Asia/Muscat': 'مسقط',
    'Africa/Cairo': 'القاهرة',
    'Asia/Amman': 'عمّان',
    'Asia/Baghdad': 'بغداد',
    'Asia/Beirut': 'بيروت',
    'Asia/Damascus': 'دمشق',
    'Asia/Aden': 'عدن',
    'Africa/Khartoum': 'الخرطوم',
    'Africa/Tripoli': 'طرابلس',
    'Africa/Tunis': 'تونس',
    'Africa/Algiers': 'الجزائر',
    'Africa/Casablanca': 'الدار البيضاء',
    'Europe/Istanbul': 'إسطنبول',
    'Europe/London': 'لندن',
    UTC: 'التوقيت العالمي المنسّق',
  };

  // Arab capitals first by name; every other zone by its Arabic zone name
  // (zones that share a name keep the same clock, so one of each is enough).
  export const gfArabicTimezones = (zones, current) => {
    const first = Object.keys(GF_TZ_AR)
      .filter(tz => zones.includes(tz) || tz === 'UTC')
      .map(tz => ({ value: tz, label: GF_TZ_AR[tz] }));
    const seen = new Set();
    const rest = [];
    zones.forEach(tz => {
      if (GF_TZ_AR[tz]) return;
      let name = '';
      try {
        name =
          new Intl.DateTimeFormat('ar', { timeZone: tz, timeZoneName: 'longGeneric' })
            .formatToParts(new Date())
            .find(p => p.type === 'timeZoneName')?.value || '';
      } catch {
        name = '';
      }
      if (!name || /[A-Za-z]/.test(name)) {
        if (tz === current) rest.push({ value: tz, label: tz });
        return;
      }
      if (seen.has(name) && tz !== current) return;
      seen.add(name);
      rest.push({ value: tz, label: name });
    });
    rest.sort((a, b) => a.label.localeCompare(b.label, 'ar'));
    return [...first, ...rest];
  };
JS
must_edit("#{ONB}/Index.vue", "Arabic lists") do |t|
  t.sub("} from './shared/constants';",
        "} from './shared/constants';\nimport { gfArabicOptions, gfArabicLanguage, gfArabicTimezones } from './shared/constants';")
   .sub("const { t } = useI18n();",
        "const { t, locale: gfUiLocale } = useI18n();\n" \
        "const gfIsAr = computed(() => String(gfUiLocale?.value || document.documentElement.lang || '').startsWith('ar'));\n" \
        "const gfLocalize = opts => (gfIsAr.value ? gfArabicOptions(opts) : opts);")
   .sub(".map(l => ({ value: l.iso_639_1_code, label: l.name }));",
        ".map(l => ({ value: l.iso_639_1_code, label: gfIsAr.value ? gfArabicLanguage(l.iso_639_1_code, l.name) : l.name }));")
   .sub(':options="USER_ROLE_OPTIONS"', ':options="gfLocalize(USER_ROLE_OPTIONS)"')
   .sub(':options="INDUSTRY_OPTIONS"', ':options="gfLocalize(INDUSTRY_OPTIONS)"')
   .sub(':options="REFERRAL_SOURCE_OPTIONS"', ':options="gfLocalize(REFERRAL_SOURCE_OPTIONS)"')
   .sub(':options="timezoneOptions"',
        ':options="gfIsAr ? gfArabicTimezones(timezoneOptions.map(o => o.value), timezone) : timezoneOptions"')
end
must_edit("#{ONB}/account-details/useAccountEnrichment.js", "Arabic first") do |t|
  t.sub("const browserLang = navigator.language?.replace('-', '_');",
        "const browserLang = codes.includes('ar') ? 'ar' : navigator.language?.replace('-', '_');")
end
log "new-account page lists in Arabic"

# --- 7. Ported from the Swiss Blue dashboard (Dec 2026), made general for every Gulfotel hotel: see patches/.
FileUtils.cp(File.join(SRC, "patches", "gulfotel_team_visibility.rb"), "config/initializers/gulfotel_team_visibility.rb")
FileUtils.cp(File.join(SRC, "patches", "gulfotel_online_default.rb"), "config/initializers/gulfotel_online_default.rb")
# Jaras tickets: no automatic assignee for ticket conversations (see patches/gulfotel_jaras.rb).
FileUtils.cp(File.join(SRC, "patches", "gulfotel_jaras.rb"), "config/initializers/gulfotel_jaras.rb")
# Jaras page inside the dashboard (board, tickets, settings): patches/jaras/ becomes one of the dashboard's
# own pages, built with its own components, so it looks and behaves like the rest. It talks to the Jaras
# service on this same address (/jaras/api) and its menu item shows only where Jaras is switched on.
JARAS = "app/javascript/dashboard/routes/dashboard/jaras"
FileUtils.mkdir_p(JARAS)
Dir[File.join(SRC, "patches", "jaras", "*.{vue,js}")].each { |f| FileUtils.cp(f, JARAS) }
%w[en ar].each do |lang|
  must_edit("app/javascript/dashboard/i18n/locale/#{lang}/settings.json", "Jaras texts (#{lang})") do |t|
    texts = JSON.parse(File.read(File.join(SRC, "patches", "jaras", "i18n.#{lang}.json"), encoding: "UTF-8"))
    JSON.pretty_generate(JSON.parse(t).merge(texts)) + "\n"
  end
end
must_edit("app/javascript/dashboard/routes/dashboard/dashboard.routes.js", "Jaras routes") do |t|
  abort "rebrand: dashboard.routes.js changed (Jaras routes)" unless t.include?("        ...captainRoutes,\n")
  t.sub("import AppContainer from './Dashboard.vue';",
        "import { routes as jarasRoutes } from './jaras/jaras.routes';\nimport AppContainer from './Dashboard.vue';")
   .sub("        ...captainRoutes,\n", "        ...captainRoutes,\n        ...jarasRoutes,\n")
end
must_edit("app/javascript/dashboard/components-next/sidebar/Sidebar.vue", "Jaras menu item") do |t|
  spots = ["import SidebarGroup from './SidebarGroup.vue';\n",
           "const currentUserId = useMapGetter('getCurrentUserID');\n",
           "    {\n      name: 'Contacts',\n"]
  abort "rebrand: Sidebar.vue changed (Jaras menu item)" unless spots.all? { |s| t.scan(s).size == 1 }
  t.sub(spots[0], spots[0] + "import { useJarasEnabled } from 'dashboard/routes/dashboard/jaras/api';\n")
   .sub(spots[1], spots[1] + <<~'JS')
     const jaras = useJarasEnabled();
     watch(accountId, id => jaras.check(id), { immediate: true });
   JS
   .sub(spots[2], <<~'JS'.gsub(/^/, "    ") + spots[2])
     ...(jaras.isEnabled(accountId.value)
       ? [
           {
             name: 'Jaras',
             label: t('JARAS.MENU'),
             icon: 'i-lucide-bell-ring',
             to: accountScopedRoute('jaras_board'),
             activeOn: ['jaras_board', 'jaras_tickets', 'jaras_settings'],
           },
         ]
       : []),
   JS
end
# Sign-in from the portal (my.gulfotel.online): see patches/gulfotel_portal_sso.rb.
FileUtils.cp(File.join(SRC, "patches", "gulfotel_portal_sso.rb"), "config/initializers/gulfotel_portal_sso.rb")
FileUtils.cp(File.join(SRC, "patches", "gulfotel_portal_sso_controller.rb"), "app/controllers/gulfotel_portal_sso_controller.rb")
FileUtils.cp(File.join(SRC, "patches", "zz_gulfotel.yml"), "config/locales/zz_gulfotel.yml")
must_edit("app/views/layouts/vueapp.html.erb", "head and body additions") do |t|
  abort "rebrand: vueapp </head> or </body> not unique" unless t.scan("</head>").size == 1 && t.scan("</body>").size == 1
  t.sub("  </head>", File.read(File.join(SRC, "patches", "head.html.erb")) + "  </head>")
   .sub("  </body>", File.read(File.join(SRC, "patches", "body.html.erb")) + "  </body>")
end
log "Swiss Blue improvements added (team visibility, online by default, message direction, All tab, menu button, Jaras tickets)"

# --- 8. Sign-in, setup and admin sign-in pages: Gulfotel look instead of the stock one.
must_edit("app/views/super_admin/application/_standalone.html.erb", "Gulfotel sign-in look") do |t|
  band = '<div class="fixed inset-x-0 top-0 h-64 bg-pixel-band [mask-image:linear-gradient(to_bottom,black,transparent)]"></div>'
  abort "rebrand: standalone pixel band not found" unless t.include?(band)
  abort "rebrand: standalone locals not found" unless t.include?("<%# locals: (heading:) -%>")
  abort "rebrand: standalone heading not found" unless t.include?("<%= heading %></h1>")
  t.sub(/\n\s*#{Regexp.escape(band)}/, "")
   .sub("<%# locals: (heading:) -%>", "<%# locals: (heading:, subheading: nil) -%>")
   .sub("<%= heading %></h1>",
        "<%= heading %></h1>\n      <% if subheading %><p class=\"mt-2 text-center text-sm leading-6 text-n-slate-11\"><%= subheading %></p><% end %>")
   .sub("</head>", <<~HTML + "</head>")
     <style>
         /* Midyaf green on the admin sign-in and setup pages */
         .bg-n-brand { background-color: #128537 !important; }
         .hover\\:bg-n-blue-10:hover { background-color: #0e6b2c !important; }
         .focus-visible\\:outline-n-brand:focus-visible { outline-color: #128537 !important; }
         input:focus { border-color: #128537; }
       </style>
   HTML
end
must_edit("app/views/installation/onboarding/index.html.erb", "setup page explanation") do |t|
  t.sub('heading: t("installation.onboarding.heading") do',
        'heading: t("installation.onboarding.heading"), subheading: (GulfotelBrand.arabic? ? ' \
        '"هذا الحساب هو المسؤول الرئيسي عن لوحة المحادثات. بعد الدخول تضيف فريقك وقنواتك." : ' \
        '"This account is the main administrator of the conversations dashboard. After signing in you add your team and channels.") do')
end
must_edit("app/views/super_admin/devise/sessions/new.html.erb", "admin sign-in explanation") do |t|
  t.sub('heading: t("super_admin.login.heading") do',
        'heading: t("super_admin.login.heading"), subheading: (GulfotelBrand.arabic? ? ' \
        '"لإدارة إعدادات النظام. للدخول إلى المحادثات استخدم صفحة الدخول المعتادة." : ' \
        '"For system settings. To work on conversations, use the normal sign-in page.") do')
end
log "sign-in pages restyled"

# Midyaf's button colour: Tailwind's n-brand is a fixed hex in theme/colors.js (the blue scale is
# overridden with CSS variables in patches/head.html.erb). #128537 keeps white button text at 4.7:1.
must_edit("theme/colors.js", "Midyaf brand colour") { |t| t.sub("brand: '#2781F6'", "brand: '#128537'") }
log "buttons and links in Midyaf green"

# --- 9. Product name and logos: Midyaf (مضياف), powered by Gulfotel.
# Logos (patches/brand/, drawn for Gulfotel) are served from /gulfotel/. The installation's
# name and logo settings follow the page language (patches/gulfotel_product_brand.rb).
FileUtils.mkdir_p("public/gulfotel")
Dir[File.join(SRC, "patches", "brand", "*.svg")].each { |f| FileUtils.cp(f, "public/gulfotel/") }
FileUtils.cp(File.join(SRC, "patches", "gulfotel_product_brand.rb"), "config/initializers/")
logos = 0
Dir["app/views/**/*.erb"].each do |f|
  logos += 1 if edit(f) do |t|
    t.gsub(%r{/brand-assets/logo_dark\.svg\?v=gulfotel}, '/gulfotel/midyaf-<%= GulfotelBrand.lang %>-dark.svg?v=2')
     .gsub(%r{/brand-assets/logo\.svg\?v=gulfotel}, '/gulfotel/midyaf-<%= GulfotelBrand.lang %>.svg?v=2')
  end
end
abort "rebrand: no page uses the product logo" if logos.zero?
powered_erb = <<~HTML
  <a href="#{HOME}" class="mt-8 flex items-center justify-center gap-2 text-xs text-n-slate-11 hover:text-n-slate-12">
          <span><%= GulfotelBrand.arabic? ? "بتقنية" : "Powered by" %></span>
          <img src="/gulfotel/gulfotel-<%= GulfotelBrand.lang %>.svg?v=3" alt="<%= GulfotelBrand.company %>" class="h-6 w-auto dark:hidden">
          <img src="/gulfotel/gulfotel-<%= GulfotelBrand.lang %>-dark.svg?v=3" alt="<%= GulfotelBrand.company %>" class="hidden h-6 w-auto dark:block">
        </a>
HTML
must_edit("app/views/super_admin/application/_standalone.html.erb", "powered by Gulfotel (setup and admin sign-in)") do |t|
  abort "rebrand: standalone </main> not unique" unless t.scan("    </main>").size == 1
  t.sub("    </main>", "      " + powered_erb + "    </main>")
end
must_edit("app/javascript/v3/views/login/Index.vue", "powered by Gulfotel (sign-in)") do |t|
  tail = "    </section>\n  </main>\n</template>"
  abort "rebrand: login page end not found" unless t.include?(tail)
  t.sub(tail, <<~VUE.chomp)
        </section>
        <a
          href="#{HOME}"
          class="flex items-center justify-center gap-2 mx-auto mt-8 text-xs text-n-slate-11 hover:text-n-slate-12"
        >
          <span>{{ $i18n.locale.startsWith('ar') ? 'بتقنية' : 'Powered by' }}</span>
          <img
            :src="`/gulfotel/gulfotel-${$i18n.locale.startsWith('ar') ? 'ar' : 'en'}.svg?v=3`"
            :alt="$i18n.locale.startsWith('ar') ? 'غلفوتيل' : 'Gulfotel'"
            class="block w-auto h-6 dark:hidden"
          />
          <img
            :src="`/gulfotel/gulfotel-${$i18n.locale.startsWith('ar') ? 'ar' : 'en'}-dark.svg?v=3`"
            :alt="$i18n.locale.startsWith('ar') ? 'غلفوتيل' : 'Gulfotel'"
            class="hidden w-auto h-6 dark:block"
          />
        </a>
      </main>
    </template>
  VUE
end
must_edit("app/views/layouts/mailer/base.liquid", "powered by Gulfotel (email footer)") do |t|
  t.gsub("{{ brand_name }}</a>.", "{{ brand_name }}</a>, powered by Gulfotel.")
   .gsub("{{ brand_name }}</span>.", "{{ brand_name }}</span>, powered by Gulfotel.")
end
log "product name Midyaf (مضياف), its logos, and powered by Gulfotel on the sign-in pages and emails"
