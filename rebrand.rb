# Gulfotel dashboard rebrand, applied on top of chatwoot/chatwoot (Community Edition, MIT).
# Runs inside the image build (see Dockerfile), on the original Chatwoot files.
#
# Goal: no user ever sees the name "Chatwoot", and Arabic pages are 100% Arabic and RTL.
#  1. Visible word "Chatwoot" -> "غلفوتيل" in Arabic files, "Gulfotel" in other files;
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
  # Gulfotel: brand name in the current page language.
  module GulfotelBrand
    def self.arabic? = I18n.locale.to_s.start_with?("ar")
    def self.name = arabic? ? "غلفوتيل" : "Gulfotel"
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
      t.gsub(WORD, "غلفوتيل")
    elsif path.end_with?(".erb")
      # inside Ruby code (<% ... %>) the literal becomes a call; in the HTML an output tag
      t = t.gsub(/<%.*?%>/m) { |code| code.gsub(/(['"])Chatwoot\1/, "GulfotelBrand.name") }
      t.gsub(WORD, "<%= GulfotelBrand.name %>")
    else
      t.gsub(WORD, "Gulfotel")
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
