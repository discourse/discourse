# frozen_string_literal: true

module Email
  module BuildEmailHelper
    def build_email(*builder_args)
      builder = Email::MessageBuilder.new(*builder_args)
      @email_theme_renderer = builder.theme_renderer
      headers(builder.header_args)
      mail(builder.build_args).tap do |message|
        # Share branding between the mailer layout and the later plain-text pass.
        message.instance_variable_set(:@discourse_email_theme_renderer, @email_theme_renderer)
        if builder.html_body_source
          message.instance_variable_set(:@discourse_html_body_source, builder.html_body_source)
        end
        if part = builder.html_part
          message.html_part = part
        end
      end
    end
  end
end
