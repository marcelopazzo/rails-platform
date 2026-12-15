module RailsPlatform
  # Inherits the host's mailer (config.parent_mailer): its sender, layout
  # and URL options.
  class ApplicationMailer < RailsPlatform.config.parent_mailer.constantize
    private
      # Links carry the locale only when it isn't the default, so apps
      # without a locale scope get clean URLs.
      def url_locale = I18n.locale == I18n.default_locale ? nil : I18n.locale
  end
end
