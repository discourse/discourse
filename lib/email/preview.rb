# frozen_string_literal: true

module Email
  class Preview
    TYPES = %w[
      digest
      password_reset
      password_reset_code
      email_login_code
      signup
      activation_reminder
      email_login
      admin_login
      account_created
      confirm_new_email
      test_email
    ].freeze
    PASSWORD_RESET_TOKEN = "preview-password-reset-token"
    EMAIL_TOKEN = "preview-email-token"
    LOGIN_CODE = "PREVIEW"

    def self.message_types
      TYPES.map { |type| { id: type, title: I18n.t("admin_js.admin.email.preview_types.#{type}") } }
    end

    def self.email_templates
      Admin::EmailTemplatesController.email_keys.map do |key|
        { id: key, title: AdminEmailTemplateSerializer.new(key).title }
      end
    end

    def self.branding_themes
      ThemeRenderer.branding_themes.filter_map do |theme|
        { id: theme.id, title: theme.name } if theme.supported?
      end
    end

    def initialize(user:, email_type: nil, locale: nil, since: nil, theme_id: nil)
      @user = user
      @email_type = email_type.presence || "digest"
      @locale = locale.presence || user.effective_locale
      @template_key = @email_type.delete_prefix("template:") if @email_type.start_with?("template:")

      if LocaleSiteSetting.supported_locales.exclude?(@locale)
        raise Discourse::InvalidParameters.new(I18n.t("email_settings.invalid_preview_locale"))
      end
      valid_template =
        @template_key && Admin::EmailTemplatesController.email_keys.include?(@template_key)
      unless TYPES.include?(@email_type) || valid_template
        raise Discourse::InvalidParameters.new(I18n.t("email_settings.invalid_preview_type"))
      end
      @since = digest_since(since) if @email_type == "digest"
      if theme_id.present?
        theme = ThemeRenderer.branding_themes.find_by(id: theme_id) if theme_id.to_s.match?(
          /\A[1-9]\d{0,9}\z/,
        )
        unless theme&.supported?
          raise Discourse::InvalidParameters.new(I18n.t("email_settings.invalid_preview_theme"))
        end
        @theme_id = theme.id
      end
    end

    def message
      @message ||= I18n.with_locale(@locale) { build_message.message }
    end

    def empty?
      message.body.to_s.blank? && message.text_part&.body.to_s.blank? &&
        message.html_part&.body.to_s.blank?
    end

    def deliver_to(recipient)
      message.to = recipient
      I18n.with_locale(@locale) do
        Sender.new(message, :email_preview, digest: @email_type == "digest").send
      end
    end

    def render
      return { subject: nil, html_content: "", text_content: "" } if empty?

      renderer = Renderer.new(message)
      {
        subject: message.subject,
        html_content: renderer.html,
        text_content: renderer.text,
        missing_translations: renderer.missing_translations.presence,
      }.compact
    end

    private

    def digest_since(since)
      since = Time.zone.parse(since) if since.is_a?(String)
      since || raise(Discourse::InvalidParameters.new(:last_seen_at))
    rescue ArgumentError
      raise Discourse::InvalidParameters.new(:last_seen_at)
    end

    def build_message
      options = { locale: @locale, preview_theme_id: @theme_id }
      if @template_key
        return(
          TestMailer.send_template_preview(
            @user.email,
            subject: template_value("subject_template"),
            body: template_value("text_body_template"),
            **options,
          )
        )
      end

      case @email_type
      when "digest"
        UserNotifications.digest(@user, since: @since, skip_unsubscribe_links: true, **options)
      when "password_reset"
        UserNotifications.forgot_password(@user, email_token: PASSWORD_RESET_TOKEN, **options)
      when "password_reset_code", "email_login_code"
        EmailLoginCodeMailer.send_code(
          @user.email,
          LOGIN_CODE,
          password_reset: @email_type == "password_reset_code",
          **options,
        )
      when "test_email"
        TestMailer.send_test(@user.email, **options)
      else
        UserNotifications.public_send(@email_type, @user, email_token: EMAIL_TOKEN, **options)
      end
    end

    def template_value(name)
      value = I18n.t("#{@template_key}.#{name}")
      value = value[:other] || value["other"] if value.is_a?(Hash)
      raise Discourse::InvalidParameters.new(:email_type) unless value.is_a?(String)
      value
    end
  end
end
