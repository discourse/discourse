# frozen_string_literal: true

require "email/message_builder"

RSpec.describe Email::MessageBuilder do
  let(:to_address) { "jake@adventuretime.ooo" }
  let(:email_subject) { "Tree Trunks has made some apple pie!" }
  let(:body) { "oh my glob Jake, Tree Trunks just made the tastiest apple pie ever!" }
  let(:builder) { Email::MessageBuilder.new(to_address, subject: email_subject, body: body) }
  let(:build_args) { builder.build_args }
  let(:header_args) { builder.header_args }
  let(:allow_reply_header) { described_class::ALLOW_REPLY_BY_EMAIL_HEADER }
  let(:subject_modifier_block) { Proc.new { |subject, opts| "modified subject" } }

  let(:body_modifier_block) { Proc.new { |subject, opts| "modified body" } }
  let(:visit_link_to_respond_modifier_block) do
    Proc.new { |subject, opts| "modified_visit_link_to_respond" }
  end
  let(:reply_by_email_modifier_block) { Proc.new { |subject, opts| "modified_reply_by_email" } }

  it "has the correct to address" do
    expect(build_args[:to]).to eq(to_address)
  end

  it "has the subject" do
    expect(builder.subject).to eq(email_subject)
  end

  it "has the body" do
    expect(builder.body).to eq(body)
  end

  context "with an appended paragraph" do
    let(:builder) do
      Email::MessageBuilder.new(
        to_address,
        subject: email_subject,
        body:,
        body_suffix_key: "system_messages.private_topic_title",
        id: 42,
      )
    end

    it "interpolates the paragraph after the supplied body" do
      expect(builder.body).to eq("#{body}\n\nTopic #42")
    end

    it "uses the same locale as the email template" do
      TranslationOverride.upsert!(:fr, "system_messages.private_topic_title", "Sujet %{id}")
      TranslationOverride.upsert!(
        :fr,
        "system_messages.welcome_invite.text_body_template",
        "Bienvenue %{username}.",
      )
      localized_builder =
        Email::MessageBuilder.new(
          to_address,
          template: "system_messages.welcome_invite",
          username: "Jake",
          locale: :fr,
          body_suffix_key: "system_messages.private_topic_title",
          id: 42,
        )

      expect(localized_builder.body).to eq("Bienvenue Jake.\n\nSujet 42")
    end

    it "places the paragraph before unsubscribe instructions and the body modifier" do
      modifier = ->(rendered, *) { "#{rendered}\nModified." }
      plugin_instance = Plugin::Instance.new
      plugin_instance.register_modifier(:message_builder_body, &modifier)
      footer_builder =
        Email::MessageBuilder.new(
          to_address,
          body:,
          body_suffix_key: "system_messages.private_topic_title",
          id: 42,
          unsubscribe_instructions: "Unsubscribe here.",
        )

      expect(footer_builder.body).to eq("#{body}\n\nTopic #42\nUnsubscribe here.\nModified.")
    ensure
      DiscoursePluginRegistry.unregister_modifier(plugin_instance, :message_builder_body, &modifier)
    end
  end

  it "uses the message_builder subject modifier properly" do
    plugin_instance = Plugin::Instance.new
    plugin_instance.register_modifier(:message_builder_subject, &subject_modifier_block)
    expect(builder.subject).to eq("modified subject")
  ensure
    DiscoursePluginRegistry.unregister_modifier(
      plugin_instance,
      :message_builder_subject,
      &subject_modifier_block
    )
  end

  it "uses the message_builder body modifier properly" do
    plugin_instance = Plugin::Instance.new
    plugin_instance.register_modifier(:message_builder_body, &body_modifier_block)
    expect(builder.body).to eq("modified body")
  ensure
    DiscoursePluginRegistry.unregister_modifier(
      plugin_instance,
      :message_builder_body,
      &body_modifier_block
    )
  end

  it "uses the message_builder_reply_by_email modifier properly" do
    plugin_instance = Plugin::Instance.new
    plugin_instance.register_modifier(
      :message_builder_reply_by_email,
      &reply_by_email_modifier_block
    )
    builder2 =
      Email::MessageBuilder.new(
        "to@to.com",
        subject: "email_subject",
        body: "body",
        allow_reply_by_email: true,
        include_respond_instructions: true,
        url: "http://localhost",
      )
    expect(builder2.reply_by_email_key).to equal("modified_reply_by_email")
  ensure
    DiscoursePluginRegistry.unregister_modifier(
      plugin_instance,
      :message_builder_reply_by_email,
      &reply_by_email_modifier_block
    )
  end

  it "uses the message_builder_visit_link_to_respond modifier" do
    plugin_instance = Plugin::Instance.new
    plugin_instance.register_modifier(
      :message_builder_visit_link_to_respond,
      &visit_link_to_respond_modifier_block
    )
    builder2 =
      Email::MessageBuilder.new(
        "to@to.com",
        subject: "email_subject",
        body: "body",
        include_respond_instructions: true,
        url: "http://localhost",
      )
    expect(builder2.template_args[:respond_instructions]).to include(
      "modified_visit_link_to_respond",
    )
  ensure
    DiscoursePluginRegistry.unregister_modifier(
      plugin_instance,
      :message_builder_visit_link_to_respond,
      &visit_link_to_respond_modifier_block
    )
  end

  it "has a utf-8 charset" do
    expect(builder.build_args[:charset]).to eq("UTF-8")
  end

  it "ask politely not to receive automated responses" do
    expect(header_args["X-Auto-Response-Suppress"]).to eq("All")
  end

  it "disables Outlook's reaction via email feature" do
    expect(header_args["x-ms-reactions"]).to eq("disallow")
  end

  describe "#html_part" do
    it "sanitizes the preview and instructions it adds to the HTML body" do
      unsafe_html = "<b onclick='alert(1)'>hi</b>"
      builder =
        Email::MessageBuilder.new(
          to_address,
          html_override:
            +"%{email_preview} %{header_instructions} %{respond_instructions} %{unsubscribe_instructions}",
          email_preview: unsafe_html,
          header_instructions: unsafe_html,
          respond_instructions: unsafe_html,
          unsubscribe_instructions: unsafe_html,
        )

      html = Nokogiri.HTML5(builder.html_part.body.to_s)
      expect(html.css("b").map(&:to_h)).to eq([{}] * 4)
    end

    it "renders the topic title as text in customized instructions" do
      TranslationOverride.upsert!("en", "user_notifications.header_instructions", "%{topic_title}")
      title = "[Verify](https://evil.example) <img src=x> \\[x"
      builder =
        Email::MessageBuilder.new(
          to_address,
          html_override: +"<div id='instructions'>%{header_instructions}</div>",
          topic_title: title,
          url: "/t/1",
        )

      instructions = Nokogiri.HTML5(builder.html_part.body.to_s).at_css("#instructions")
      expect(instructions.text.strip).to eq(title)
    end
  end

  describe "recipient_username" do
    it "sets recipient_username when recipient_user is provided" do
      user = Fabricate(:user, username: "recipient_user")
      builder =
        Email::MessageBuilder.new(user.email, subject: "test", body: "test", recipient_user: user)
      expect(builder.template_args[:recipient_username]).to eq("recipient_user")
    end

    it "does not set recipient_username when recipient_user is not provided" do
      builder = Email::MessageBuilder.new("test@test.com", subject: "test", body: "test")
      expect(builder.template_args[:recipient_username]).to be_nil
    end
  end

  describe "include_respond_instructions" do
    context "when include_respond_instructions is false" do
      let(:private_reply) { false }
      let(:builder) do
        Email::MessageBuilder.new(
          "to@to.com",
          subject: "test",
          body: "test",
          include_respond_instructions: false,
          url: "/t/123",
          participants: %w[moe joe],
          private_reply: private_reply,
        )
      end

      it "does not include any instructions" do
        expect(builder.template_args[:respond_instructions]).to eq("")
      end

      context "for a private_reply" do
        let(:private_reply) { true }

        it "includes the pm_participants instruction" do
          expect(builder.template_args[:respond_instructions]).to eq(
            I18n.t("user_notifications.pm_participants", builder.template_args),
          )
        end
      end
    end

    context "when include_respond_instructions is true" do
      let(:other_opts) { {} }
      let(:builder) do
        Email::MessageBuilder.new(
          "to@to.com",
          {
            subject: "test",
            body: "test",
            include_respond_instructions: true,
            allow_reply_by_email: true,
            participants: %w[moe joe],
            url: "/t/123",
          }.merge(other_opts),
        )
      end

      context "when only_reply_by_email" do
        let(:other_opts) { { only_reply_by_email: true } }

        it "includes the correct instructions" do
          expect(builder.template_args[:respond_instructions]).to eq(
            Email::MessageBuilder::INSTRUCTIONS_SEPARATOR +
              I18n.t("user_notifications.only_reply_by_email", builder.template_args),
          )
        end

        context "for private_reply to regular users" do
          let(:other_opts) do
            { private_reply: true, username: "someguy", only_reply_by_email: true }
          end

          it "includes the correct instructions" do
            expect(builder.template_args[:respond_instructions]).to eq(
              Email::MessageBuilder::INSTRUCTIONS_SEPARATOR +
                I18n.t("user_notifications.only_reply_by_email_pm", builder.template_args),
            )
          end
        end

        context "for private_reply to system users" do
          let(:other_opts) do
            {
              private_reply: true,
              username: Discourse.system_user.username,
              only_reply_by_email: true,
            }
          end

          it "only includes a button for respond_instructions" do
            expect(builder.template_args[:respond_instructions]).to eq(
              Email::MessageBuilder::INSTRUCTIONS_SEPARATOR +
                I18n.t(
                  "user_notifications.only_reply_by_email_pm_button_only",
                  builder.template_args,
                ),
            )
          end
        end
      end

      context "when not only_reply_by_email" do
        it "includes the correct instructions when allowing reply by email" do
          SiteSetting.manual_polling_enabled = true
          SiteSetting.reply_by_email_address = "test+%{reply_key}@test.com"
          SiteSetting.reply_by_email_enabled = true

          expect(builder.template_args[:respond_instructions]).to eq(
            Email::MessageBuilder::INSTRUCTIONS_SEPARATOR +
              I18n.t("user_notifications.reply_by_email", builder.template_args),
          )
        end

        it "includes the correct instructions when not allowing reply by email" do
          expect(builder.template_args[:respond_instructions]).to eq(
            Email::MessageBuilder::INSTRUCTIONS_SEPARATOR +
              I18n.t("user_notifications.visit_link_to_respond", builder.template_args),
          )
        end

        context "for private_reply to regular users" do
          let(:other_opts) { { private_reply: true, username: "someguy" } }

          it "includes the correct instructions" do
            expect(builder.template_args[:respond_instructions]).to eq(
              Email::MessageBuilder::INSTRUCTIONS_SEPARATOR +
                I18n.t("user_notifications.visit_link_to_respond_pm", builder.template_args),
            )
          end
        end

        context "for private_reply to system users" do
          let(:other_opts) { { private_reply: true, username: Discourse.system_user.username } }

          it "only includes a button for respond_instructions" do
            expect(builder.template_args[:respond_instructions]).to eq(
              Email::MessageBuilder::INSTRUCTIONS_SEPARATOR +
                I18n.t(
                  "user_notifications.visit_link_to_respond_pm_button_only",
                  builder.template_args,
                ),
            )
          end
        end
      end
    end
  end

  describe "reply by email" do
    context "without allow_reply_by_email" do
      it "does not have a X-Discourse-Reply-Key" do
        expect(header_args["X-Discourse-Reply-Key"]).to be_blank
      end

      it "returns a Reply-To header that's the same as From" do
        expect(header_args["Reply-To"]).to eq(build_args[:from])
      end
    end

    context "with allow_reply_by_email" do
      let(:reply_by_email_builder) do
        Email::MessageBuilder.new(to_address, allow_reply_by_email: true)
      end

      context "with the SiteSetting enabled" do
        before do
          SiteSetting.stubs(:reply_by_email_enabled?).returns(true)
          SiteSetting.stubs(:reply_by_email_address).returns("r+%{reply_key}@reply.myforum.com")
        end

        it "returns a Reply-To header with the reply key" do
          expect(reply_by_email_builder.header_args["Reply-To"]).to eq(
            "\"#{SiteSetting.title}\" <r+%{reply_key}@reply.myforum.com>",
          )

          expect(reply_by_email_builder.header_args[allow_reply_header]).to eq(true)
        end

        it "cleans up the site title" do
          SiteSetting.stubs(:title).returns(">>>Obnoxious Title: Deal, \"With\" It<<<")

          expect(reply_by_email_builder.header_args["Reply-To"]).to eq(
            "\"Obnoxious Title Deal With It\" <r+%{reply_key}@reply.myforum.com>",
          )

          expect(reply_by_email_builder.header_args[allow_reply_header]).to eq(true)
        end
      end

      context "with the SiteSetting disabled" do
        before { SiteSetting.stubs(:reply_by_email_enabled?).returns(false) }

        it "returns a Reply-To header that's the same as From" do
          expect(reply_by_email_builder.header_args["Reply-To"]).to eq(
            reply_by_email_builder.build_args[:from],
          )

          expect(reply_by_email_builder.header_args[allow_reply_header]).to eq(nil)
        end
      end
    end

    context "with allow_reply_by_email and private_reply" do
      let(:reply_by_email_builder) do
        Email::MessageBuilder.new(
          to_address,
          allow_reply_by_email: true,
          private_reply: true,
          from_alias: "Username",
        )
      end

      context "with the SiteSetting enabled" do
        before do
          SiteSetting.stubs(:reply_by_email_enabled?).returns(true)

          SiteSetting.stubs(:reply_by_email_address).returns("r+%{reply_key}@reply.myforum.com")
        end

        it "returns a Reply-To header with the reply key" do
          expect(reply_by_email_builder.header_args["Reply-To"]).to eq(
            "\"Username\" <r+%{reply_key}@reply.myforum.com>",
          )

          expect(reply_by_email_builder.header_args[allow_reply_header]).to eq(true)
        end
      end

      context "with the SiteSetting disabled" do
        before { SiteSetting.stubs(:reply_by_email_enabled?).returns(false) }

        it "returns a Reply-To header that's the same as From" do
          expect(reply_by_email_builder.header_args["Reply-To"]).to eq(
            reply_by_email_builder.build_args[:from],
          )

          expect(reply_by_email_builder.header_args[allow_reply_header]).to eq(nil)
        end
      end
    end
  end

  describe "custom headers" do
    let(:custom_headers_string) do
      " Precedence : bulk | :: | No-colon | No-Value: | Multi-colon : : value : : | Auto-Submitted : auto-generated "
    end
    let(:custom_headers_result) do
      {
        "Precedence" => "bulk",
        "Multi-colon" => ": value : :",
        "Auto-Submitted" => "auto-generated",
      }
    end

    it "custom headers builder" do
      expect(Email::MessageBuilder.custom_headers(custom_headers_string)).to eq(
        custom_headers_result,
      )
    end

    it "empty headers builder" do
      expect(Email::MessageBuilder.custom_headers("")).to eq({})
    end

    it "null headers builder" do
      expect(Email::MessageBuilder.custom_headers(nil)).to eq({})
    end
  end

  describe "header args" do
    let(:additional_opts) { {} }
    let(:message_with_header_args) do
      Email::MessageBuilder.new(
        to_address,
        {
          body: "hello world",
          topic_id: 1234,
          post_id: 4567,
          show_tags_in_subject: "foo bar baz",
          show_category_in_subject: "random",
          username: "elbarto",
        }.merge(additional_opts),
      )
    end

    it "passes through a post_id" do
      expect(message_with_header_args.header_args["X-Discourse-Post-Id"]).to eq("4567")
    end

    it "passes through a topic_id" do
      expect(message_with_header_args.header_args["X-Discourse-Topic-Id"]).to eq("1234")
    end

    it "uses the default reply-to header" do
      expect(message_with_header_args.header_args["Reply-To"]).to eq(
        "\"Discourse\" <#{SiteSetting.notification_email}>",
      )
    end

    it "passes through the topic tags" do
      expect(message_with_header_args.header_args["X-Discourse-Tags"]).to eq("foo bar baz")
    end

    it "passes through the topic category" do
      expect(message_with_header_args.header_args["X-Discourse-Category"]).to eq("random")
    end

    it "passes through the username" do
      expect(message_with_header_args.header_args["X-Discourse-Sender"]).to eq("elbarto")
    end

    context "when allow_reply_by_email is enabled " do
      let(:additional_opts) { { allow_reply_by_email: true } }

      it "uses the reply by email address if that is enabled" do
        SiteSetting.manual_polling_enabled = true
        SiteSetting.reply_by_email_address = "test+%{reply_key}@test.com"
        SiteSetting.reply_by_email_enabled = true
        expect(message_with_header_args.header_args["Reply-To"]).to eq(
          "\"Discourse\" <test+%{reply_key}@test.com>",
        )
      end
    end

    context "when allow_reply_by_email is enabled and use_from_address_for_reply_to is enabled but no from address is specified" do
      let(:additional_opts) { { allow_reply_by_email: true, use_from_address_for_reply_to: true } }

      it "uses the notification_email address, the default reply-to header" do
        SiteSetting.manual_polling_enabled = true
        SiteSetting.reply_by_email_address = "test+%{reply_key}@test.com"
        SiteSetting.reply_by_email_enabled = true
        expect(message_with_header_args.header_args["Reply-To"]).to eq(
          "\"Discourse\" <#{SiteSetting.notification_email}>",
        )
      end
    end

    context "when allow_reply_by_email is enabled and use_from_address_for_reply_to is enabled and from is specified" do
      let(:additional_opts) do
        { allow_reply_by_email: true, use_from_address_for_reply_to: true, from: "team@test.com" }
      end

      it "removes the reply-to header because it is identical to the from header" do
        SiteSetting.manual_polling_enabled = true
        SiteSetting.reply_by_email_address = "test+%{reply_key}@test.com"
        SiteSetting.reply_by_email_enabled = true
        expect(message_with_header_args.header_args["Reply-To"]).to eq(nil)
      end
    end
  end

  describe "unsubscribe link" do
    context "with add_unsubscribe_link false" do
      it "has no unsubscribe header by default" do
        expect(builder.header_args["List-Unsubscribe"]).to be_blank
      end

      it "doesn't have the user preferences url in the body" do
        expect(builder.body).not_to match(builder.template_args[:user_preferences_url])
      end
    end

    context "with add_unsubscribe_link true" do
      let(:message_with_unsubscribe) do
        Email::MessageBuilder.new(
          to_address,
          body: "hello world",
          add_unsubscribe_link: true,
          url: "/t/1234",
          unsubscribe_url: "/t/1234/unsubscribe",
        )
      end

      it "has an List-Unsubscribe header" do
        expect(message_with_unsubscribe.header_args["List-Unsubscribe"]).to be_present
      end

      it "has the List-Unsubscribe-Post header" do
        expect(message_with_unsubscribe.header_args["List-Unsubscribe-Post"]).to eq(
          "List-Unsubscribe=One-Click",
        )
      end

      it "has the unsubscribe url in the body" do
        expect(message_with_unsubscribe.body).to match("/t/1234/unsubscribe")
      end

      it "does not add unsubscribe via email link without site setting set" do
        expect(message_with_unsubscribe.body).to_not match(
          /mailto:reply@#{Discourse.current_hostname}\?subject=unsubscribe/,
        )
      end
    end
  end

  describe "template_args" do
    let(:template_args) { builder.template_args }

    it "has site title as email_prefix when `SiteSetting.email_prefix` is not present" do
      expect(template_args[:email_prefix]).to eq(SiteSetting.title)
    end

    it "has email prefix as email_prefix when `SiteSetting.email_prefix` is present" do
      SiteSetting.email_prefix = "some email prefix"
      expect(template_args[:email_prefix]).to eq(SiteSetting.email_prefix)
    end

    it "has the base url" do
      expect(template_args[:base_url]).to eq(Discourse.base_url)
    end

    it "has the user_preferences_url" do
      expect(template_args[:user_preferences_url]).to eq("#{Discourse.base_url}/my/preferences")
    end
  end

  describe "email prefix in subject" do
    context "when use_site_subject is true" do
      let(:message_with_email_prefix) do
        Email::MessageBuilder.new(to_address, body: "hello world", use_site_subject: true)
      end

      it "when email_prefix is set it should be present in subject" do
        SiteSetting.email_prefix = "some email prefix"
        expect(message_with_email_prefix.subject).to match(SiteSetting.email_prefix)
      end
    end
  end

  describe "template" do
    let(:templated_builder) { Email::MessageBuilder.new(to_address, template: "mystery") }
    let(:rendered_template) { "rendered template" }

    it "renders the body without querying for unused tags" do
      template = "user_notifications.user_replied"
      TranslationOverride.upsert!(I18n.locale, "#{template}.text_body_template", "%{message}")
      builder = described_class.new(to_address, template:, message: body, tag_names: ["bug"])

      expect(builder.body).to eq(body)

      queries = track_sql_queries { builder.body }

      expect(queries).to be_empty
    end

    it "renders plain tag names when tagging is disabled" do
      SiteSetting.tagging_enabled = false
      template = "user_notifications.user_replied"
      TranslationOverride.upsert!(I18n.locale, "#{template}.text_body_template", "%{optional_tags}")
      builder =
        described_class.new(
          to_address,
          template:,
          tag_names: %w[bug support],
          show_tags_in_subject: "bug support",
        )

      expect(builder.body).to eq("bug support ")
    end

    it "has the subject rendered from a template" do
      I18n
        .expects(:t)
        .with("mystery.subject_template", templated_builder.template_args)
        .returns(rendered_template)
      expect(templated_builder.subject).to eq(rendered_template)
    end

    context "when use_site_subject is true" do
      let(:templated_builder) do
        Email::MessageBuilder.new(
          to_address,
          template: "user_notifications.user_replied",
          use_site_subject: true,
          topic_title: "Topic Title",
        )
      end

      after { I18n.reload! }

      it "can use subject override" do
        override =
          TranslationOverride.upsert!(
            I18n.locale,
            "user_notifications.user_replied.subject_template",
            "my customized subject",
          )
        override.save!
        expect(templated_builder.subject).to eq(override.value)
      end

      it "can use interpolation arguments in the override" do
        SiteSetting.email_prefix = "some email prefix"
        override =
          TranslationOverride.upsert!(
            I18n.locale,
            "user_notifications.user_replied.subject_template",
            "[%{site_name}] %{topic_title} my customized subject",
          ).save!
        expect(templated_builder.subject).to match("some email prefix")
        expect(templated_builder.subject).to match("customized subject")
      end
    end

    context "when opts[:locale] differs from the ambient locale" do
      after { I18n.reload! }

      it "applies subject TranslationOverride and subject_re from opts[:locale]" do
        TranslationOverride.upsert!(
          "fr",
          "user_notifications.user_replied.subject_template",
          "%{optional_re}Sujet personnalisé : %{topic_title}",
        )
        TranslationOverride.upsert!("fr", "subject_re", "Rép : ")

        localized_builder =
          Email::MessageBuilder.new(
            to_address,
            template: "user_notifications.user_replied",
            use_site_subject: true,
            add_re_to_subject: true,
            topic_title: "Bonjour",
            locale: "fr",
          )

        expect(localized_builder.subject).to eq("Rép : Sujet personnalisé : Bonjour")
      end

      it "ignores ambient-locale subject overrides when opts[:locale] has none" do
        SiteSetting.email_subject = "Site subject: %{topic_title}"
        TranslationOverride.upsert!(
          :en,
          "user_notifications.user_replied.subject_template",
          "English override",
        )

        localized_builder =
          Email::MessageBuilder.new(
            to_address,
            template: "user_notifications.user_replied",
            use_site_subject: true,
            topic_title: "Bonjour",
            locale: "fr",
          )

        # the en-only override feeds neither wording nor format for the fr
        # mail, so the configured site subject must be retained
        expect(localized_builder.subject).to eq("Site subject: Bonjour")
      end

      it "uses opts[:locale] for subject_re with use_site_subject and use_topic_title_subject" do
        SiteSetting.email_subject = "[%{site_name}] %{optional_re}%{topic_title}"
        TranslationOverride.upsert!("fr", "subject_re", "Rép : ")

        site_subject_builder =
          Email::MessageBuilder.new(
            to_address,
            body: "hello",
            use_site_subject: true,
            add_re_to_subject: true,
            topic_title: "Bonjour",
            locale: "fr",
          )
        topic_title_builder =
          Email::MessageBuilder.new(
            to_address,
            body: "hello",
            use_topic_title_subject: true,
            add_re_to_subject: true,
            topic_title: "Bonjour",
            locale: "fr",
          )

        expect(site_subject_builder.subject).to eq("[#{SiteSetting.title}] Rép : Bonjour")
        expect(topic_title_builder.subject).to eq("Rép : Bonjour")
      end

      it "checks preview and improved subject existence in opts[:locale]" do
        SiteSetting.simple_email_subject = true
        I18n.exists?("custom_email.preview", :fr)
        I18n.backend.store_translations(
          :fr,
          custom_email: {
            preview: "Aperçu FR",
            subject_template: "Sujet FR",
            subject_template_improved: "Sujet amélioré FR",
          },
        )

        localized_builder =
          Email::MessageBuilder.new(to_address, template: "custom_email", locale: "fr")

        expect(localized_builder.header_args["X-Discourse-Email-Preview"]).to eq("Aperçu FR")
        expect(localized_builder.subject).to eq("Sujet amélioré FR")
      end
    end

    context "when template arguments include html" do
      it "escapes arguments for html body" do
        bad_title = "<a href=\"https://zelda.com\">a bad link</a>"
        bad_user_name = "<a href=\"https://link.com\">link</a>"

        builder =
          Email::MessageBuilder.new(
            to_address,
            {
              template: "invite_mailer",
              topic_title: bad_title,
              inviter_name: bad_user_name,
              topic_excerpt: "an excerpt",
              site_title: "hyrule",
              site_description: "kingdom",
              invite_link: "link.com/invite",
            },
          )

        expect(builder.body).to include(bad_title, bad_user_name)
        expect(builder.html_body_source).to eq(<<~EMAIL)
          &amp;lt;a href=&amp;quot;https://link.com&amp;quot;&amp;gt;link&amp;lt;/a&amp;gt; invited you to a discussion

          > **&amp;lt;a href=&amp;quot;https://zelda.com&amp;quot;&amp;gt;a bad link&amp;lt;/a&amp;gt;**
          >
          > an excerpt

          at

          > hyrule -- kingdom

          If you're interested, click the link below:

          link.com/invite
        EMAIL
      end

      it "renders literal_template_args as HTML escaped text without interpreting markup" do
        TranslationOverride.upsert!(
          "en",
          "system_messages.email_reject_empty.text_body_template",
          "Title: %{former_title}\n\n<%{destination}>\n\n[Link](%{destination})",
        )
        untrusted_title = "&#10;**bold** <script>alert(1)</script> \\& %{destination}"
        builder =
          Email::MessageBuilder.new(
            to_address,
            template: "system_messages.email_reject_empty",
            former_title: untrusted_title,
            destination: "https://evil.example/attr",
            literal_template_args: %i[former_title destination],
          )

        doc = Nokogiri::HTML5.parse(builder.html_part.body.to_s)

        expect(builder.body).to include(untrusted_title, "https://evil.example/attr")
        expect(doc.css("strong, script")).to be_empty
        expect(doc.text).to include(untrusted_title, "<https://evil.example/attr>")
        expect(doc.css("a").map { |link| link["href"] }).not_to include("https://evil.example/attr")
      end
    end
  end

  describe "from field" do
    it "has the default from" do
      SiteSetting.title = ""
      expect(build_args[:from]).to eq(SiteSetting.notification_email)
    end

    it "title setting will be added if present" do
      SiteSetting.title = "Dog Talk"
      expect(build_args[:from]).to eq("\"Dog Talk\" <#{SiteSetting.notification_email}>")
    end

    let(:finn_email) { "finn@adventuretime.ooo" }
    let(:custom_from) { Email::MessageBuilder.new(to_address, from: finn_email).build_args }

    it "allows us to override from" do
      expect(custom_from[:from]).to eq(finn_email)
    end

    let(:aliased_from) { Email::MessageBuilder.new(to_address, from_alias: "Finn the Dog") }

    it "allows us to alias the from address" do
      expect(aliased_from.build_args[:from]).to eq(
        "\"Finn the Dog\" <#{SiteSetting.notification_email}>",
      )
    end

    let(:custom_aliased_from) do
      Email::MessageBuilder.new(to_address, from_alias: "Finn the Dog", from: finn_email)
    end

    it "allows us to alias a custom from address" do
      expect(custom_aliased_from.build_args[:from]).to eq("\"Finn the Dog\" <#{finn_email}>")
    end

    it "email_site_title will be added if it's set" do
      SiteSetting.email_site_title = "The Forum"
      expect(build_args[:from]).to eq("\"The Forum\" <#{SiteSetting.notification_email}>")
    end

    it "email_site_title overrides title" do
      SiteSetting.title = "Dog Talk"
      SiteSetting.email_site_title = "The Forum"
      expect(build_args[:from]).to eq("\"The Forum\" <#{SiteSetting.notification_email}>")
    end

    it "cleans up aliases in the from_alias arg" do
      builder =
        Email::MessageBuilder.new(to_address, from_alias: "Finn: the Dog, <3", from: finn_email)
      expect(builder.build_args[:from]).to eq("\"Finn the Dog 3\" <#{finn_email}>")
    end

    it "cleans up the email_site_title" do
      SiteSetting.stubs(:email_site_title).returns("::>>>Best \"Forum\", EU: Award Winning<<<")
      expect(build_args[:from]).to eq(
        "\"Best Forum EU Award Winning\" <#{SiteSetting.notification_email}>",
      )
    end
  end
end
