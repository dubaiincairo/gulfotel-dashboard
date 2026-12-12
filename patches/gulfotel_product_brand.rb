# Gulfotel: the dashboard is the Gulfotel product Midyaf (مضياف).
# Whatever the super admin saved as installation name or logo, every page (dashboard, sign-in,
# emails, help center, survey) shows the product name and its logo in the page language:
# Arabic page -> «مضياف» and the Arabic wordmark, English page -> "Midyaf" and the English wordmark.
# The logo files are in public/gulfotel/ (copied from patches/brand/ by rebrand.rb).
# LOGO_THUMBNAIL (favicon, small square mark) stays as configured.
module GulfotelProductBrand
  NAME_KEYS = %w[INSTALLATION_NAME BRAND_NAME].freeze

  def get(*args)
    config = super
    lang = GulfotelBrand.lang
    NAME_KEYS.each { |key| config[key] = GulfotelBrand.name if config.key?(key) }
    config["LOGO"] = "/gulfotel/midyaf-#{lang}.svg" if config.key?("LOGO")
    config["LOGO_DARK"] = "/gulfotel/midyaf-#{lang}-dark.svg" if config.key?("LOGO_DARK")
    config
  end

  def get_value(key)
    return GulfotelBrand.name if NAME_KEYS.include?(key.to_s)

    super
  end
end

Rails.application.config.to_prepare do
  GlobalConfig.singleton_class.prepend(GulfotelProductBrand) unless GlobalConfig.singleton_class < GulfotelProductBrand
end
