# Gulfotel dashboard rebrand, applied on top of chatwoot/chatwoot (Community Edition, MIT).
# Runs inside the image build (see Dockerfile). Idempotent.
#
# - Visible word "Chatwoot" in translations and page/email templates ->
#   "غلفوتيل" in Arabic files, "Gulfotel" everywhere else.
#   Code names are untouched: ChatwootApp, Chatwoot.config, Chatwoot::X, chatwoot.com links.
# - The "Powered by" strip in the chat widget / help center is removed (language rule:
#   no "powered by" lines).
# Chatwoot's LICENSE file stays in the image.

WORD = /(?<![\/.@\w:-])Chatwoot(?![\w\/:-])(?!\.\w)/
AR_FILE = %r{(^|/)ar(/|\.json\z|\.yml\z)|\.ar\.yml\z}

files = Dir["config/locales/**/*.yml"] +
        Dir["app/javascript/**/i18n/locale/**/*.json"] +
        Dir["app/javascript/**/i18n/locale/*.json"] +
        Dir["app/views/**/*.{erb,liquid}"]

changed = 0
files.uniq.each do |path|
  text = File.read(path, encoding: "UTF-8")
  name = path.match?(AR_FILE) ? "غلفوتيل" : "Gulfotel"
  out = text.gsub(WORD, name)
  next if out == text
  File.write(path, out)
  changed += 1
end
puts "rebrand: #{changed} file(s) renamed"

branding = "app/javascript/shared/components/Branding.vue"
if File.exist?(branding)
  text = File.read(branding)
  out = text.sub('v-if="globalConfig.brandName && !disableBranding"', 'v-if="false"')
  File.write(branding, out) if out != text
  puts "rebrand: powered-by strip removed"
end
