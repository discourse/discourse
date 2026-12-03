# frozen_string_literal: true

module Email
  module BuildEmailHelper
    def build_email(*builder_args)
      builder = Email::MessageBuilder.new(*builder_args)
      @email_theme_renderer =
        Email::ThemeRenderer.new(
          unsubscribe_url: builder.template_args[:unsubscribe_url],
          locale: builder.template_args[:locale] || I18n.locale,
          theme_id: builder.template_args[:theme_id],
          preview_theme: builder.template_args[:preview_theme],
        )
      headers(builder.header_args)
      mail(builder.build_args).tap do |message|
        # Share resolved branding between HTML generation and the later plain-text pass.
        message&.instance_variable_set(:@discourse_email_theme_renderer, @email_theme_renderer)
        if builder.template_args[:locale].present?
          message&.instance_variable_set(:@discourse_email_locale, builder.template_args[:locale])
        end
        if builder.html_body_source
          message.instance_variable_set(:@discourse_html_body_source, builder.html_body_source)
        end
        if message && h = builder.html_part(theme_renderer: @email_theme_renderer)
          message.html_part = h
        end
      end
    end
  end
end
