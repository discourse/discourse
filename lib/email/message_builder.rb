# frozen_string_literal: true

# Builds a Mail::Message we can use for sending. Optionally supports using a template
# for the body and subject
module Email
  class MessageBuilder
    attr_reader :template_args, :reply_by_email_key, :html_body_source

    ALLOW_REPLY_BY_EMAIL_HEADER = "X-Discourse-Allow-Reply-By-Email"
    INSTRUCTIONS_SEPARATOR = "---\n"

    def initialize(to, opts = nil)
      @to = to
      @opts = opts || {}
      @template_args = {
        site_name: SiteSetting.title,
        email_prefix: SiteSetting.email_prefix.presence || SiteSetting.title,
        base_url: Discourse.base_url,
        user_preferences_url: "#{Discourse.base_url}/my/preferences",
        hostname: Discourse.current_hostname,
      }.merge!(@opts)
      @template_args.delete(:literal_template_args)

      if @opts[:recipient_user].present?
        @template_args[:recipient_username] = @opts[:recipient_user].username
      end

      # the instructions and preview are cooked, so the title must stay text there
      markdown_args = @template_args
      if @template_args[:topic_title].present?
        markdown_args =
          @template_args.merge(
            topic_title: MessageBuilder.escape_markdown(@template_args[:topic_title]),
          )
      end

      if @opts[:template].present? && I18n.exists?("#{@opts[:template]}.preview", email_locale)
        @template_args[:email_preview] ||= I18n.t("#{@opts[:template]}.preview", markdown_args)
      end

      return if @template_args[:url].blank?

      header_instructions_key =
        case @opts[:topic_reply_restriction]
        when :read_only
          "user_notifications.header_instructions_read_only"
        when :web_only
          "user_notifications.header_instructions_closed"
        else
          "user_notifications.header_instructions"
        end
      @template_args[:header_instructions] ||= I18n.t(header_instructions_key, markdown_args)
      @visit_link_to_respond_key =
        DiscoursePluginRegistry.apply_modifier(
          :message_builder_visit_link_to_respond,
          "user_notifications.visit_link_to_respond",
          @opts,
          @to,
        )
      @reply_by_email_key =
        DiscoursePluginRegistry.apply_modifier(
          :message_builder_reply_by_email,
          "user_notifications.reply_by_email",
          @opts,
          @to,
        )

      if @opts[:include_respond_instructions] == false
        if @opts[:private_reply]
          @template_args[:respond_instructions] = I18n.t(
            "user_notifications.pm_participants",
            markdown_args,
          )
        else
          @template_args[:respond_instructions] = ""
        end
      else
        if @opts[:topic_reply_restriction] == :read_only
          respond_instructions_key = "user_notifications.respond_instructions_read_only"
        elsif @opts[:topic_reply_restriction] == :web_only
          respond_instructions_key = "user_notifications.visit_link_to_respond_button_only"
        elsif @opts[:only_reply_by_email]
          respond_instructions_key = +"user_notifications.only_reply_by_email"
          if @opts[:private_reply]
            if @opts[:username] == Discourse.system_user.username
              respond_instructions_key << "_pm_button_only"
            else
              respond_instructions_key << "_pm"
            end
          end
        else
          respond_instructions_key =
            (
              if allow_reply_by_email?
                +@reply_by_email_key
              else
                +@visit_link_to_respond_key
              end
            )
          if @opts[:private_reply]
            if @opts[:username] == Discourse.system_user.username
              respond_instructions_key << "_pm_button_only"
            else
              respond_instructions_key << "_pm"
            end
          end
        end
        @template_args[:respond_instructions] = (
          if respond_instructions_key != ""
            INSTRUCTIONS_SEPARATOR + I18n.t(respond_instructions_key, markdown_args)
          else
            ""
          end
        )
      end

      if @opts[:add_unsubscribe_link]
        unsubscribe_string =
          if @opts[:mailing_list_mode]
            "unsubscribe_mailing_list"
          elsif SiteSetting.unsubscribe_via_email_footer
            "unsubscribe_link_and_mail"
          else
            "unsubscribe_link"
          end
        @template_args[:unsubscribe_instructions] = I18n.t(unsubscribe_string, markdown_args)
      end
    end

    def subject
      has_override =
        TranslationOverride.exists?(
          locale: email_locale.to_s,
          translation_key: "#{@opts[:template]}.subject_template",
        )

      if @opts[:template] && has_override
        augmented_template_args =
          @template_args.merge(
            site_name: @template_args[:email_prefix],
            optional_re:
              @opts[:add_re_to_subject] ? I18n.t("subject_re", locale: email_locale) : "",
            optional_pm: @opts[:private_reply] ? @template_args[:subject_pm] : "",
            optional_cat: format_category,
            optional_tags: format_tags,
            topic_title: @template_args[:topic_title] ? @template_args[:topic_title] : "",
          )
        subject = I18n.t("#{@opts[:template]}.subject_template", augmented_template_args)
      elsif @opts[:use_site_subject]
        subject = String.new(SiteSetting.email_subject)
        subject.gsub!("%{site_name}") { @template_args[:email_prefix] }
        subject.gsub!("%{optional_re}") do
          @opts[:add_re_to_subject] ? I18n.t("subject_re", locale: email_locale) : ""
        end
        subject.gsub!("%{optional_pm}") { @opts[:private_reply] ? @template_args[:subject_pm] : "" }
        subject.gsub!("%{optional_cat}") { format_category }
        subject.gsub!("%{optional_tags}") { format_tags }
        if @template_args[:topic_title]
          subject.gsub!("%{topic_title}") { @template_args[:topic_title] }
        end
      elsif @opts[:use_topic_title_subject]
        subject = @opts[:add_re_to_subject] ? I18n.t("subject_re", locale: email_locale) : ""
        subject = "#{subject}#{@template_args[:topic_title]}"
      elsif @opts[:template]
        subject_key = "#{@opts[:template]}.subject_template"

        if SiteSetting.simple_email_subject && I18n.exists?("#{subject_key}_improved", email_locale)
          subject_key += "_improved"
        end

        subject = I18n.t(subject_key, @template_args)
      else
        subject = @opts[:subject]
      end

      DiscoursePluginRegistry.apply_modifier(:message_builder_subject, subject, @opts, @to)
    end

    def theme_renderer
      @theme_renderer ||=
        ThemeRenderer.new(
          unsubscribe_url: @template_args[:unsubscribe_url],
          locale: @template_args[:locale],
          preview_theme_id: @template_args[:preview_theme_id],
        )
    end

    def html_part
      locals =
        if html_override = @opts[:html_override]
          { html_body: interpolate_html_override(html_override).html_safe }
        elsif rule = @opts[:community_rule]
          {
            html_body: moderation_notice_html(rule).html_safe,
            email_preview: @template_args[:email_preview],
          }
        elsif @opts[:template] && @opts[:literal_template_args].present?
          {
            html_body: literal_template_html.html_safe,
            email_preview: @template_args[:email_preview],
          }
        else
          return
        end

      locals[:email_theme_renderer] = theme_renderer

      html =
        UserNotificationRenderer.render(template: "layouts/email_template", format: :html, locals:)
      html = DiscoursePluginRegistry.apply_modifier(:message_builder_html_part, html, @opts, @to)

      Mail::Part.new do
        content_type "text/html; charset=UTF-8"
        body html
      end
    end

    def body
      @html_body_source = nil

      if @opts[:template]
        args =
          @template_args.merge(
            optional_re: "",
            optional_pm: "",
            optional_cat: format_category,
            optional_tags: ->(_) { format_tag_hashtags },
          )
        key = "#{@opts[:template]}.text_body_template"
        body = I18n.t(key, args).dup

        # Only the copy cooked as Markdown needs escaped interpolation values.
        unless @opts[:html_override]
          html_args = args.dup
          html_args[:inviter_name] = escaped_template_arg(:inviter_name) if args.key?(:inviter_name)
          if @opts.key?(:body_topic_title)
            html_args[:topic_title] = ERB::Util.html_escape(@opts[:body_topic_title])
          elsif args.key?(:topic_title)
            html_args[:topic_title] = escaped_template_arg(:topic_title)
          end
          html_args[:message] = @opts[:html_message] if @opts[:html_message]
          if html_args != args
            source = I18n.t(key, html_args).dup
            @html_body_source = finish_body(source) if source != body
          end
        end
      else
        body = @opts[:body].dup
      end

      if rule = @opts[:community_rule]
        guideline = Dsa::ModerationGuideline.email_text(rule:, locale: email_locale)
        body = "#{body.rstrip}\n\n#{guideline}"
      end

      finish_body(body)
    end

    def build_args
      args = {
        to: @to,
        subject: subject,
        body: body,
        charset: "UTF-8",
        from: from_value,
        cc: @opts[:cc],
        bcc: @opts[:bcc],
      }

      args[:delivery_method_options] = @opts[:delivery_method_options] if @opts[
        :delivery_method_options
      ]
      args[:delivery_method_options] = (args[:delivery_method_options] || {}).merge(
        return_response: true,
      )

      args
    end

    def header_args
      result = {}

      if @template_args[:email_preview].present?
        result["X-Discourse-Email-Preview"] = @template_args[:email_preview]
      end

      if @opts[:add_unsubscribe_link]
        if unsubscribe_url = @template_args[:unsubscribe_url].presence
          result["List-Unsubscribe"] = "<#{unsubscribe_url}>"
          result["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
        else
          result["List-Unsubscribe"] = "<#{@template_args[:user_preferences_url]}>"
        end
      end

      result["X-Discourse-Post-Id"] = @opts[:post_id].to_s if @opts[:post_id]
      result["X-Discourse-Post-Ids"] = @opts[:post_ids].join(",") if @opts[:post_ids].present?
      result["X-Discourse-Topic-Id"] = @opts[:topic_id].to_s if @opts[:topic_id]
      result["X-Discourse-Topic-Ids"] = @opts[:topic_ids].join(",") if @opts[:topic_ids].present?

      # At this point these have been filtered by the recipient's guardian for visibility,
      # see UserNotifications#send_notification_email
      result["X-Discourse-Tags"] = @template_args[:show_tags_in_subject] if @opts[
        :show_tags_in_subject
      ]
      result["X-Discourse-Category"] = @template_args[:show_category_in_subject] if @opts[
        :show_category_in_subject
      ]

      # Mimics X-GitHub-Sender, which identifies the GitHub user that originated the message,
      # useful to filter and prioritize mail.
      result["X-Discourse-Sender"] = @opts[:username] if @opts[:username].present?

      # Please, don't send us automatic responses...
      result["X-Auto-Response-Suppress"] = "All"

      # Disable Outlook's noisy "reaction via email" feature
      result["x-ms-reactions"] = "disallow"

      if !allow_reply_by_email?
        # This will end up being the notification_email, which is a
        # noreply address.
        result["Reply-To"] = from_value
      else
        # The only reason we use from address for reply to is for group
        # SMTP emails, where the person will be replying to the group's
        # email_username.
        if !@opts[:use_from_address_for_reply_to]
          result[ALLOW_REPLY_BY_EMAIL_HEADER] = true
          result["Reply-To"] = reply_by_email_address
        else
          # No point in adding a reply-to header if it is going to be identical
          # to the from address/alias. If the from option is not present, then
          # the default reply-to address is used.
          result["Reply-To"] = from_value if from_value != alias_email(@opts[:from])
        end
      end

      result.merge(MessageBuilder.custom_headers(SiteSetting.email_custom_headers))
    end

    # keeps user text from adding links, images or tags to cooked Markdown
    def self.escape_markdown(text)
      text.gsub(/[\\\[\]<]/) { |character| "\\#{character}" }
    end

    def self.custom_headers(string)
      result = {}
      string
        .split("|")
        .each do |item|
          header = item.split(":", 2)
          if header.length == 2
            name = header[0].strip
            value = header[1].strip
            result[name] = value if name.length > 0 && value.length > 0
          end
        end unless string.nil?
      result
    end

    protected

    def allow_reply_by_email?
      SiteSetting.reply_by_email_enabled? && reply_by_email_address.present? &&
        @opts[:allow_reply_by_email]
    end

    def private_reply?
      allow_reply_by_email? && @opts[:private_reply]
    end

    def from_value
      return @from_value if @from_value
      @from_value = @opts[:from] || SiteSetting.notification_email
      @from_value = alias_email(@from_value)
    end

    def reply_by_email_address
      return @reply_by_email_address if @reply_by_email_address
      return nil if SiteSetting.reply_by_email_address.blank?

      @reply_by_email_address = SiteSetting.reply_by_email_address.dup

      @reply_by_email_address =
        if private_reply?
          alias_email(@reply_by_email_address)
        else
          site_alias_email(@reply_by_email_address)
        end
    end

    def alias_email(source)
      if @opts[:from_alias].blank? && SiteSetting.email_site_title.blank? &&
           SiteSetting.title.blank?
        return source
      end

      if @opts[:from_alias].present?
        %Q|"#{Email.cleanup_alias(@opts[:from_alias])}" <#{source}>|
      elsif source == SiteSetting.notification_email || source == SiteSetting.reply_by_email_address
        site_alias_email(source)
      else
        source
      end
    end

    def site_alias_email(source)
      from_alias = Email.site_title
      %Q|"#{Email.cleanup_alias(from_alias)}" <#{source}>|
    end

    private

    def interpolate_html_override(html_override)
      # these can hold user content, such as participant names or customized
      # translations interpolating a topic title
      %i[
        unsubscribe_instructions
        email_preview
        header_instructions
        respond_instructions
      ].each do |key|
        next if html_override.exclude?("%{#{key}}")

        cooked = @template_args[key].present? ? PrettyText.cook(@template_args[key]) : ""
        html_override.gsub!("%{#{key}}") { cooked }
      end
      html_override
    end

    def template_body
      return @opts[:body].dup unless @opts[:template]

      template_args =
        @template_args.merge(
          optional_re: "",
          optional_pm: "",
          optional_cat: format_category,
          optional_tags: ->(_) { format_tag_hashtags },
        )

      %i[topic_title inviter_name].each do |key|
        template_args[key] = escaped_template_arg(key) if @template_args.key?(key)
      end

      if @opts.key?(:body_topic_title)
        template_args[:topic_title] = ERB::Util.html_escape(@opts[:body_topic_title])
      end

      I18n.t("#{@opts[:template]}.text_body_template", template_args).dup
    end

    def append_body_footer(body)
      if key = @template_args[:body_suffix_key]
        paragraph = I18n.t(key, @template_args)
        body = "#{body.rstrip}\n\n#{paragraph}"
      end

      if @template_args[:unsubscribe_instructions].present?
        body << "\n"
        body << @template_args[:unsubscribe_instructions]
      end
      body
    end

    def finish_body(body)
      body = append_body_footer(body)
      DiscoursePluginRegistry.apply_modifier(:message_builder_body, body, @opts, @to)
    end

    def moderation_notice_html(rule)
      user_id = @opts[:recipient_user]&.id
      original = PrettyText.cook(CGI.unescapeHTML(template_body), user_id:)
      guideline = Dsa::ModerationGuideline.email_html(rule:, locale: email_locale)
      footer = PrettyText.cook(CGI.unescapeHTML(append_body_footer(+"")), user_id:)
      "#{original}#{guideline}#{footer}"
    end

    def literal_template_html
      args =
        @template_args.merge(
          optional_re: "",
          optional_pm: "",
          optional_cat: format_category,
          optional_tags: ->(_) { format_tag_hashtags },
        )
      replacements = {}
      Array(@opts[:literal_template_args]).each do |literal_key|
        key = literal_key.to_sym
        next unless args.key?(key)

        value = args[key].to_s
        if value.empty?
          args[key] = ""
        else
          token = "0#{SecureRandom.hex(16).tr("0-9a-f", "bcdfghjkmnpqrstz")}"
          args[key] = token
          replacements[token] = value
        end
      end

      source = finish_body(I18n.t("#{@opts[:template]}.text_body_template", args).dup)
      cooked =
        PrettyText.cook(
          CGI.unescapeHTML(source),
          user_id: @opts[:recipient_user]&.id,
          features: {
            "watched-words" => false,
            "censored" => false,
          },
          disable_emojis: true,
        )
      return cooked if replacements.empty?

      cooked.gsub(Regexp.union(replacements.keys)) do |token|
        ERB::Util.html_escape(replacements[token]).gsub(/\r\n?|\n/, "<br>")
      end
    end

    def email_locale
      @opts[:locale].presence || I18n.locale
    end

    def escaped_template_arg(key)
      value = template_args[key].dup
      # explicitly escaped twice, as Mailers will mark the body as html_safe
      once_escaped = String.new(ERB::Util.html_escape(value))
      ERB::Util.html_escape(once_escaped)
    end

    def format_category
      if @template_args[:show_category_in_subject]
        "[#{@template_args[:show_category_in_subject]}] "
      else
        ""
      end
    end

    def format_tags
      if @template_args[:show_tags_in_subject]
        "#{@template_args[:show_tags_in_subject]} "
      else
        ""
      end
    end

    def format_tag_hashtags
      return "" if @opts[:tag_names].blank?
      return format_tags if HashtagAutocompleteService.data_source_types.exclude?("tag")

      guardian = @opts[:recipient_user]&.guardian || Guardian.new
      hashtags = HashtagAutocompleteService.new(guardian).hashtags_for("tag", @opts[:tag_names])
      "#{hashtags.join(" ")} "
    end
  end
end
