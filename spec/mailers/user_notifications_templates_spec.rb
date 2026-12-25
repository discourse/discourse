# frozen_string_literal: true

RSpec.describe UserNotifications do
  let(:user) { Fabricate(:admin) }

  def expects_build_with(condition)
    UserNotifications.any_instance.expects(:build_email).with(user.email, condition)
    mailer =
      UserNotifications.public_send(
        mail_type,
        user,
        notification_type: Notification.types[notification.notification_type],
        notification_data_hash: notification.data_hash,
        post: notification.post,
      )

    mailer.message
  end

  shared_examples "supports reply by email" do
    context "with reply_by_email" do
      it "sets allow_reply_by_email when the feature is enabled" do
        expects_build_with(has_entry(:allow_reply_by_email, true))
      end
    end
  end

  shared_examples "no reply by email" do
    context "with reply_by_email" do
      it "doesn't support reply by email" do
        expects_build_with(Not(has_entry(:allow_reply_by_email, true)))
      end
    end
  end

  shared_examples "respect for private_email" do
    context "with private_email" do
      it "doesn't include topic title or slug for regular users" do
        SiteSetting.private_email = true

        mailer =
          UserNotifications.public_send(
            mail_type,
            user,
            notification_type: Notification.types[notification.notification_type],
            notification_data_hash: notification.data_hash,
            post: notification.post,
          )
        message = mailer.message

        topic = notification.post.topic
        expect(message.html_part.body.to_s).not_to include(topic.title)
        expect(message.html_part.body.to_s).not_to include(topic.slug)
        expect(message.text_part.body.to_s).not_to include(topic.title)
        expect(message.text_part.body.to_s).not_to include(topic.slug)
      end

      it "still links back to the topic for staged users" do
        skip_types = %i[linked quoted mentioned group_mentioned]
        if skip_types.include?(notification_type)
          skip "Staged users don't receive #{notification_type} emails"
        end

        invite_types = %i[invited_to_private_message invited_to_topic watching_first_post]
        if invite_types.include?(notification_type)
          skip "Invite-type emails use a different template structure"
        end

        SiteSetting.private_email = true
        user.update!(staged: true)

        mailer =
          UserNotifications.public_send(
            mail_type,
            user,
            notification_type: Notification.types[notification.notification_type],
            notification_data_hash: notification.data_hash,
            post: notification.post,
          )
        message = mailer.message

        slugless_path = notification.post.topic.slugless_url
        expect(message.html_part.body.to_s).to include(slugless_path)
        expect(message.text_part.body.to_s).to include(slugless_path)
      end
    end
  end

  # The parts of emails that are derived from templates are translated
  shared_examples "sets user locale" do
    context "with set locale for translating templates" do
      it "sets the locale" do
        expects_build_with(has_key(:locale))
      end
    end
  end

  shared_examples "notification email building" do |invitation: false|
    let(:post) { Fabricate(:post, user: user) }
    let(:mail_type) { "user_#{notification_type}" }
    let(:mail_template) { "user_notifications.#{mail_type}" }
    let(:username) { "walterwhite" }
    let(:notification) do
      Fabricate(
        :notification,
        user: user,
        topic: post.topic,
        notification_type: Notification.types[notification_type],
        post_number: post.post_number,
        data: { original_username: username }.to_json,
      )
    end

    describe "email building" do
      it "has a username" do
        expects_build_with(has_entry(:username, username))
      end

      it "has a url" do
        expects_build_with(has_key(:url))
      end

      it "has a template" do
        expects_build_with(has_entry(:template, mail_template))
      end

      it "overrides the html part" do
        expects_build_with(has_key(:html_override))
      end

      it "has a message" do
        expects_build_with(has_key(:message))
      end

      it "has a context" do
        expects_build_with(has_key(:context))
      end

      it "has an unsubscribe link" do
        expects_build_with(has_key(:add_unsubscribe_link))
      end

      it "has an post_id" do
        expects_build_with(has_key(:post_id))
      end

      it "has an topic_id" do
        expects_build_with(has_key(:topic_id))
      end

      it "uses the user's name as from_alias" do
        SiteSetting.enable_names = true
        SiteSetting.display_name_on_posts = true
        expects_build_with(has_entry(:from_alias, user.name))
      end

      it "omits the user's name from from_alias when display_name_on_posts is disabled" do
        SiteSetting.enable_names = false
        SiteSetting.display_name_on_posts = false
        expects_build_with(has_entry(:from_alias, "walterwhite"))
      end

      it "explains how to respond" do
        expects_build_with(Not(has_entry(:include_respond_instructions, false)))
      end

      it "omits response instructions for suspended users" do
        User.any_instance.stubs(:suspended?).returns(true)
        expects_build_with(has_entry(:include_respond_instructions, false))
      end

      if invitation
        shared_examples "an invitation preserving its literal title" do |custom_body:|
          before do
            if custom_body
              TranslationOverride.upsert!(
                SiteSetting.default_locale,
                "#{mail_template}.text_body_template",
                custom_body,
              )
              TranslationOverride.upsert!(
                SiteSetting.default_locale,
                "#{mail_template}.subject_template",
                "Invitation: %{topic_title}",
              )
            end
          end

          it "preserves the literal title and invitation link without changing the subject" do
            title = 'Planning *notes* `draft` [agenda] (updated) \ & <details>'
            post.topic.update!(title: title)
            notification.data_hash[:topic_title] = title
            mail =
              UserNotifications.public_send(
                mail_type,
                user,
                notification_type: notification_type,
                notification_data_hash: notification.data_hash,
                post: post,
              )
            html = Nokogiri::HTML5.fragment(Email::Renderer.new(mail).html)

            expect(mail.subject).to include(title)
            expect(html.css("a[href='#{post.topic.url}']").map(&:text)).to include(title)
            expect(html.css("em, code, details")).to be_empty
            expect(html.text.scan(title).size).to eq(
              custom_body&.include?("%{topic_title}") ? 2 : 1,
            )
          end
        end

        context "with the default invitation body" do
          include_examples "an invitation preserving its literal title", custom_body: nil
        end

        context "with a customized invitation message" do
          include_examples "an invitation preserving its literal title", custom_body: "%{message}"
        end

        context "with a customized invitation title and message" do
          include_examples "an invitation preserving its literal title",
                           custom_body: "%{topic_title}\n\n%{message}"
        end
      end

      context "when customized" do
        let(:custom_body) do
          body = +<<~BODY
            You are now officially notified.
            %{header_instructions}
            %{message} %{respond_instructions}
            %{topic_title_url_encoded}
            %{site_title_url_encoded}
          BODY

          body << "%{context}" if notification_type != :invited_to_topic
          body
        end

        before do
          TranslationOverride.upsert!(
            SiteSetting.default_locale,
            "#{mail_template}.text_body_template",
            custom_body,
          )
        end

        it "does not use the default html_override" do
          expects_build_with(Not(has_key(:html_override)))
        end
      end
    end
  end

  describe "user mentioned email" do
    include_examples "notification email building" do
      let(:notification_type) { :mentioned }

      include_examples "respect for private_email"
      include_examples "supports reply by email"
      include_examples "sets user locale"
    end

    context "when the recipient uses a different locale" do
      fab!(:user) { Fabricate(:user, locale: "de") }
      fab!(:post)
      fab!(:notification) { Fabricate(:mentioned_notification, user:, post:) }

      before { SiteSetting.allowed_user_locales = "all" }

      let(:mail) do
        UserNotifications.user_mentioned(
          user,
          post:,
          notification_type: notification.notification_type,
          notification_data_hash: notification.data_hash,
        )
      end

      let(:body_key) { "user_notifications.user_mentioned.text_body_template" }

      it "uses the recipient locale for the sender display name override" do
        TranslationOverride.upsert!("de", "email_from", "Nachricht von %{site_name}")

        expect(mail[:from].display_names).to eq(["Nachricht von #{Email.site_title}"])
        expect(I18n.locale).to eq(:en)
      end

      it "renders the recipient's customized body in both text and HTML" do
        custom_body = "Du wurdest in einem Beitrag erwähnt."
        TranslationOverride.upsert!("de", body_key, custom_body)

        renderer = Email::Renderer.new(mail)
        expect(renderer.text).to include(custom_body)
        expect(renderer.html).to include(custom_body)
        expect(I18n.locale).to eq(:en)
      end

      after do
        TranslationOverride.revert!("de", [body_key, "email_from"])
        TranslationOverride.revert!(SiteSetting.default_locale.to_s, body_key)
      end

      it "serves the text-only mail when only the default locale has a body override" do
        # Matches the pre-existing default-locale suppression: the de recipient
        # keeps its stock body text (the en override only wins for locales with
        # no translation), and the stock HTML is dropped so both parts agree.
        TranslationOverride.upsert!(SiteSetting.default_locale, body_key, "Custom English body")

        renderer = Email::Renderer.new(mail)
        expect(mail.html_part).to be_nil
        expect(renderer.text).to include(post.raw)
        expect(renderer.text).not_to include("Custom English body")
        expect(I18n.locale).to eq(:en)
      end

      it "uses the fallback locale's customized body in both parts when the recipient locale has no translation" do
        custom_body = "Customized fallback body"
        TranslationOverride.upsert!(SiteSetting.default_locale, body_key, custom_body)

        # Saving an override schedules a reload. Load German before removing its template.
        I18n.with_locale(:de) { I18n.ensure_all_loaded! }
        I18n.backend.store_translations(
          :de,
          user_notifications: {
            user_mentioned: {
              text_body_template: nil,
            },
          },
        )

        renderer = Email::Renderer.new(mail)

        expect(renderer.text).to include(custom_body)
        expect(renderer.html).to include(custom_body)
        expect(I18n.locale).to eq(:en)
      end
    end
  end

  describe "group mentioned email" do
    include_examples "notification email building" do
      let(:notification_type) { :group_mentioned }
      let(:post) { Fabricate(:private_message_post) }
      let(:user) { post.user }
      let(:mail_type) { "group_mentioned" }
      let(:mail_template) { "user_notifications.user_#{notification_type}_pm" }

      include_examples "respect for private_email"
      include_examples "supports reply by email"
      include_examples "sets user locale"
    end
  end

  describe "user replied" do
    include_examples "notification email building" do
      let(:notification_type) { :replied }

      include_examples "respect for private_email"
      include_examples "supports reply by email"
      include_examples "sets user locale"
    end
  end

  describe "user quoted" do
    include_examples "notification email building" do
      let(:notification_type) { :quoted }

      include_examples "respect for private_email"
      include_examples "supports reply by email"
      include_examples "sets user locale"
    end
  end

  describe "user posted" do
    include_examples "notification email building" do
      let(:notification_type) { :posted }

      include_examples "respect for private_email"
      include_examples "supports reply by email"
      include_examples "sets user locale"
    end
  end

  describe "invitation email attribution" do
    fab!(:inviter) { Fabricate(:user, trust_level: TrustLevel[2], name: "Message Inviter") }
    fab!(:invitee, :user)

    shared_examples "identifying the inviter of an existing conversation" do |notification_type:|
      it "identifies the inviter in the message and sender name" do
        SiteSetting.enable_names = true
        SiteSetting.display_name_on_email_from = true
        post = invited_post

        post.topic.invite(inviter, invitee.username)
        notification = invitee.notifications.find_by!(topic_id: post.topic_id)

        mail =
          UserNotifications.public_send(
            "user_#{notification_type}",
            invitee,
            notification_type: notification_type,
            notification_data_hash: notification.data_hash,
            post: notification.post,
          )

        expect(mail.text_part.body.decoded).to include("#{inviter.username} invited you")
        expect(mail[:from].display_names).to eq([inviter.name])
      end
    end

    context "when another user started the private message" do
      let(:invited_post) { Fabricate(:private_message_post, recipient: inviter) }

      include_examples "identifying the inviter of an existing conversation",
                       notification_type: "invited_to_private_message"
    end

    context "when another user started the topic" do
      let(:invited_post) { Fabricate(:post) }

      include_examples "identifying the inviter of an existing conversation",
                       notification_type: "invited_to_topic"
    end
  end

  describe "invitation email titles" do
    fab!(:inviter) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:invitee, :user)

    shared_examples "escaping HTML in invitation titles" do |destination:|
      it "renders HTML in a #{destination} title as text" do
        post =
          if destination == :private_message
            Fabricate(:private_message_post, recipient: inviter)
          else
            Fabricate(:post)
          end
        post.topic.update!(title: %(<img src="x" onerror="alert(1)"> Meeting & planning))
        post.topic.invite(inviter, invitee.username)
        notification = invitee.notifications.find_by!(topic_id: post.topic_id)
        notification_type = "invited_to_#{destination}"
        mail =
          UserNotifications.public_send(
            "user_#{notification_type}",
            invitee,
            notification_type: notification_type,
            notification_data_hash: notification.data_hash,
            post: notification.post,
          )
        renderer = Email::Renderer.new(mail)
        html = Nokogiri::HTML5.fragment(renderer.html)

        expect(html.css("[onerror], img[src='x']")).to be_empty
        expect(html.text).to include(post.topic.title)
        expect(renderer.text).to eq(mail.text_part.body.decoded)
        expect(html.css("a").map { |link| link["href"] }).to include(post.topic.url)
      end
    end

    context "when the invitation opens a private message" do
      include_examples "escaping HTML in invitation titles", destination: :private_message
    end

    context "when the invitation opens a topic" do
      include_examples "escaping HTML in invitation titles", destination: :topic
    end
  end

  describe "watched word HTML replacements in invitation emails" do
    fab!(:inviter) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:invitee, :user)

    it "renders the HTML replacement as text" do
      Fabricate(
        :watched_word,
        action: WatchedWord.actions[:replace],
        word: "invited",
        replacement: "<b>replaced</b>",
        html: true,
      )
      post = Fabricate(:private_message_post, recipient: inviter)
      post.topic.invite(inviter, invitee.username)
      notification = invitee.notifications.find_by!(topic_id: post.topic_id)

      mail =
        UserNotifications.user_invited_to_private_message(
          invitee,
          notification_type: "invited_to_private_message",
          notification_data_hash: notification.data_hash,
          post: notification.post,
        )
      renderer = Email::Renderer.new(mail)

      expect(renderer.html).not_to include("<b>replaced</b>")
      expect(renderer.html).to include("&lt;b&gt;replaced&lt;/b&gt;")
    end
  end

  describe "user invited to a private message" do
    include_examples "notification email building", invitation: true do
      let(:notification_type) { :invited_to_private_message }
      let(:post) { Fabricate(:private_message_post) }
      let(:user) { post.user }
      let(:mail_template) { "user_notifications.user_#{notification_type}_pm" }

      include_examples "respect for private_email"
      include_examples "no reply by email"
      include_examples "sets user locale"
    end
  end

  describe "group invited to a private message" do
    include_examples "notification email building", invitation: true do
      let(:notification_type) { :invited_to_private_message }
      let(:post) { Fabricate(:private_message_post) }
      let(:user) { post.user }
      let(:group) { Fabricate(:group) }
      let(:mail_template) { "user_notifications.user_#{notification_type}_pm_group" }

      before do
        notification.data_hash[:group_id] = group.id
        notification.save!
      end

      it "includes the group name" do
        expects_build_with(has_entry(:group_name, group.name))
      end

      include_examples "respect for private_email"
      include_examples "no reply by email"
      include_examples "sets user locale"
    end
  end

  describe "user invited to a topic" do
    let(:notification_type) { :invited_to_topic }

    include_examples "notification email building", invitation: true do
      include_examples "respect for private_email"
      include_examples "no reply by email"
      include_examples "sets user locale"
    end

    context "when showing the right name in 'From' field" do
      fab!(:inviter, :user)
      fab!(:invitee, :user)

      let(:notification) do
        Fabricate(
          :notification,
          notification_type: Notification.types[:invited_to_topic],
          user: invitee,
          topic: post.topic,
          post_number: post.post_number,
          data: {
            topic_title: post.topic.title,
            display_username: inviter.username,
            original_user_id: inviter.id,
            original_username: inviter.username,
          }.to_json,
        )
      end

      let(:mailer) do
        UserNotifications.public_send(
          "user_invited_to_topic",
          invitee,
          notification_type: Notification.types[notification.notification_type],
          notification_data_hash: notification.data_hash,
          post: notification.post,
        )
      end

      it "uses the inviter's username when names are disabled" do
        SiteSetting.enable_names = false

        expect(mailer.message.to_s).to include(
          "From: #{inviter.username} <#{SiteSetting.notification_email}>",
        )
      end

      it "uses the inviter's name as the sender" do
        expect(mailer.message.to_s).to include(
          "From: #{inviter.name} <#{SiteSetting.notification_email}>",
        )
      end
    end
  end

  describe "watching first post" do
    include_examples "notification email building" do
      let(:notification_type) { :invited_to_topic }

      include_examples "respect for private_email"
      include_examples "no reply by email"
      include_examples "sets user locale"
    end
  end

  describe "#notification_email" do
    let!(:plugin) { Plugin::Instance.new }
    let(:response_by_user) { Fabricate(:user, name: "John Doe") }
    let(:category) { Fabricate(:category, name: "India") }

    let(:topic) { Fabricate(:topic, category: category, title: "Super cool topic") }

    let(:user) { Fabricate(:user) }
    let(:post) { Fabricate(:post, topic: topic, raw: "This is My super duper cool topic") }
    let(:response) do
      Fabricate(
        :basic_reply,
        topic: post.topic,
        user: response_by_user,
        raw: "@#{user.username} response to post",
      )
    end
    let(:notification) { Fabricate(:mentioned_notification, user: user, post: response) }
    let!(:modify_post) do
      Proc.new do |email_options|
        email_options[:post].cooked = "modified post"
        email_options
      end
    end

    it "allows plugins to control #notification_email" do
      DiscoursePluginRegistry.register_modifier(
        plugin,
        :user_notification_email_options,
        &modify_post
      )

      mail =
        UserNotifications.user_mentioned(
          user,
          post: response,
          notification_type: notification.notification_type,
          notification_data_hash: notification.data_hash,
        )
      mail_html = mail.html_part.body.to_s
      expect(mail_html.scan("modified post").count).to eq(1)
    ensure
      DiscoursePluginRegistry.unregister_modifier(
        plugin,
        :user_notification_email_options,
        &modify_post
      )
    end
  end

  describe "recipient_username" do
    fab!(:user)
    fab!(:topic)
    fab!(:post) { Fabricate(:post, topic: topic) }
    fab!(:response) { Fabricate(:basic_reply, topic: topic) }
    fab!(:notification) { Fabricate(:mentioned_notification, user: user, post: response) }

    it "includes recipient_username in notification emails" do
      TranslationOverride.upsert!(
        I18n.locale,
        "user_notifications.user_mentioned.text_body_template",
        "Hello %{recipient_username}, %{username} mentioned you on %{topic_title}",
      )

      mail =
        UserNotifications.user_mentioned(
          user,
          post: response,
          notification_type: notification.notification_type,
          notification_data_hash: notification.data_hash,
        )
      expect(mail.body.to_s).to include("Hello #{user.username}")
    end
  end

  # notification emails derived from templates are translated into the user's locale
  shared_context "with notification derived from template" do
    let(:user) { Fabricate(:user, locale: locale) }
    let(:notification) { Fabricate(:notification, user: user) }
  end

  describe "notifications from template" do
    shared_examples "applying the site locale policy to notification mail" do |mail_type_name:, expected_locale:|
      include_context "with notification derived from template"

      let(:locale) { "fr" }
      let(:mail_type) { mail_type_name }

      it "uses the locale allowed by site policy" do
        expects_build_with(has_entry(:locale, expected_locale))
      end
    end

    context "when user locale is allowed" do
      before { SiteSetting.allowed_user_locales = "all" }

      context "with signup mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "signup",
                         expected_locale: "fr"
      end

      context "with signup_after_approval mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "signup_after_approval",
                         expected_locale: "fr"
      end

      context "with confirm_old_email mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "confirm_old_email",
                         expected_locale: "fr"
      end

      context "with notify_old_email mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "notify_old_email",
                         expected_locale: "fr"
      end

      context "with confirm_new_email mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "confirm_new_email",
                         expected_locale: "fr"
      end

      context "with forgot_password mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "forgot_password",
                         expected_locale: "fr"
      end

      context "with admin_login mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "admin_login",
                         expected_locale: "fr"
      end

      context "with account_created mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "account_created",
                         expected_locale: "fr"
      end
    end

    context "when user locale is not allowed" do
      before do
        user
        SiteSetting.allowed_user_locales = ""
      end

      context "with signup mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "signup",
                         expected_locale: "en"
      end

      context "with signup_after_approval mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "signup_after_approval",
                         expected_locale: "en"
      end

      context "with notify_old_email mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "notify_old_email",
                         expected_locale: "en"
      end

      context "with confirm_old_email mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "confirm_old_email",
                         expected_locale: "en"
      end

      context "with confirm_new_email mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "confirm_new_email",
                         expected_locale: "en"
      end

      context "with forgot_password mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "forgot_password",
                         expected_locale: "en"
      end

      context "with admin_login mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "admin_login",
                         expected_locale: "en"
      end

      context "with account_created mail" do
        include_examples "applying the site locale policy to notification mail",
                         mail_type_name: "account_created",
                         expected_locale: "en"
      end
    end
  end

  describe "#participants" do
    fab!(:group1) { Fabricate(:group, name: "group1") }
    fab!(:group2) { Fabricate(:group, name: "group2") }
    fab!(:group3) { Fabricate(:group, name: "group3") }
    fab!(:user1) { Fabricate(:user, username: "one", name: nil, groups: [group1, group2]) }
    fab!(:user2) { Fabricate(:user, username: "two", name: nil, groups: [group1]) }
    fab!(:user3) { Fabricate(:user, username: "three", name: nil, groups: [group3]) }
    fab!(:user4) { Fabricate(:user, username: "four", name: nil, groups: [group1, group3]) }
    fab!(:admin) { Fabricate(:admin, username: "admin", name: nil) }

    fab!(:topic) do
      t = Fabricate(:private_message_topic, title: "Super cool topic")
      t.allowed_users = [user1, user2, user3, user4, admin]
      t.allowed_groups = [group1]
      t
    end
    fab!(:posts) do
      [
        Fabricate(:post, topic: topic, post_number: 1, user: user2),
        Fabricate(:post, topic: topic, post_number: 2, user: user1),
        Fabricate(:post, topic: topic, post_number: 3, user: user2),
        Fabricate(:small_action, topic: topic, post_number: 4, user: admin),
        Fabricate(:post, topic: topic, post_number: 5, user: user4),
        Fabricate(:post, topic: topic, post_number: 6, user: user3),
        Fabricate(:post, topic: topic, post_number: 7, user: user4),
      ]
    end

    it "returns a list of participants (except for the recipient), groups first, followed by users in order of their last reply" do
      expect(UserNotifications.participants(posts.last, user3)).to eq(
        "[group1 (3)](http://test.localhost/g/group1), " \
          "[four](http://test.localhost/u/four), [two](http://test.localhost/u/two), [one](http://test.localhost/u/one), " \
          "[admin](http://test.localhost/u/admin)",
      )
    end

    it "caps the list according to site setting" do
      SiteSetting.max_participant_names = 3
      list =
        "[group1 (3)](http://test.localhost/g/group1), [four](http://test.localhost/u/four), [two](http://test.localhost/u/two)"
      expect(UserNotifications.participants(posts.last, user3)).to eq(
        I18n.t("user_notifications.more_pm_participants", participants: list, count: 2),
      )
    end

    it "orders groups by user count" do
      SiteSetting.max_participant_names = 3
      topic.allowed_groups = [group1, group2, group3]

      list =
        "[group1 (3)](http://test.localhost/g/group1), [group3 (2)](http://test.localhost/g/group3), [group2 (1)](http://test.localhost/g/group2)"
      expect(UserNotifications.participants(posts.last, user3)).to eq(
        I18n.t("user_notifications.more_pm_participants", participants: list, count: 4),
      )
    end

    it "orders users by their last reply and user id" do
      expect(UserNotifications.participants(posts[-3], user4)).to eq(
        "[group1 (3)](http://test.localhost/g/group1), " \
          "[two](http://test.localhost/u/two), [one](http://test.localhost/u/one), [three](http://test.localhost/u/three), " \
          "[admin](http://test.localhost/u/admin)",
      )
    end

    it "prefers full group names when available" do
      SiteSetting.max_participant_names = 2
      topic.allowed_groups = [group1, group2]

      group2.update!(full_name: "Awesome Group")

      list =
        "[group1 (3)](http://test.localhost/g/group1), [Awesome Group (1)](http://test.localhost/g/group2)"
      expect(UserNotifications.participants(posts.last, user3)).to eq(
        I18n.t("user_notifications.more_pm_participants", participants: list, count: 4),
      )
    end

    it "always uses usernames when prioritize_username_in_ux is enabled" do
      user4.update!(name: "James Bond")
      user1.update!(name: "Indiana Jones")

      SiteSetting.prioritize_username_in_ux = true
      expect(UserNotifications.participants(posts.last, user3)).to eq(
        "[group1 (3)](http://test.localhost/g/group1), " \
          "[four](http://test.localhost/u/four), [two](http://test.localhost/u/two), [one](http://test.localhost/u/one), " \
          "[admin](http://test.localhost/u/admin)",
      )

      SiteSetting.prioritize_username_in_ux = false
      expect(UserNotifications.participants(posts.last, user3)).to eq(
        "[group1 (3)](http://test.localhost/g/group1), " \
          "[James Bond](http://test.localhost/u/four), [two](http://test.localhost/u/two), [Indiana Jones](http://test.localhost/u/one), " \
          "[admin](http://test.localhost/u/admin)",
      )
    end

    it "reveals the email address of staged users if enabled" do
      user4.update!(staged: true, email: "james.bond@mi6.invalid")
      user1.update!(staged: true, email: "indiana.jones@example.com")

      SiteSetting.prioritize_username_in_ux = true
      expect(UserNotifications.participants(posts.last, user3, reveal_staged_email: true)).to eq(
        "[group1 (3)](http://test.localhost/g/group1), james.bond@mi6.invalid, [two](http://test.localhost/u/two), " \
          "indiana.jones@example.com, [admin](http://test.localhost/u/admin)",
      )
    end

    it "does only include human users" do
      topic.allowed_users << Discourse.system_user

      expect(UserNotifications.participants(posts.last, user3)).to eq(
        "[group1 (3)](http://test.localhost/g/group1), " \
          "[four](http://test.localhost/u/four), [two](http://test.localhost/u/two), [one](http://test.localhost/u/one), " \
          "[admin](http://test.localhost/u/admin)",
      )
    end
  end

  describe ".account_deleted" do
    fab!(:reviewable) { Fabricate(:reviewable_flagged_post, reviewable_scores: []) }

    context "when the dsa_reporting_enabled site setting is enabled" do
      before do
        enable_dsa_reporting
        SiteSetting.dsa_moderation_appeal_email = "appeals@example.com"
      end

      it "includes appeal instructions in account deletion emails" do
        mail = UserNotifications.account_deleted("user@example.com", reviewable)

        expect(mail.body.decoded).to include("To appeal this decision, contact appeals@example.com")
      end
    end

    it "includes flag reason for standard flags" do
      Fabricate(
        :reviewable_score,
        reviewable: reviewable,
        reviewable_score_type: PostActionType.types[:spam],
      )

      reviewable.reload
      mail = UserNotifications.account_deleted("user@example.com", reviewable)

      expect(mail.body).to include(I18n.t("flag_reasons.spam"))
      expect(mail.body).to_not include(I18n.t("flag_reasons.illegal"))
    end

    it "includes flag reason for automated system flags" do
      Fabricate(
        :reviewable_score,
        reviewable: reviewable,
        reviewable_score_type: ReviewableScore.types[:needs_approval],
      )
      reviewable.reload

      mail = UserNotifications.account_deleted("user@example.com", reviewable)

      expect(mail.body).to include(I18n.t("flag_reasons.needs_approval"))
      expect(mail.body).to_not include(I18n.t("flag_reasons.spam"))
    end

    it "falls back to the default spam reason if no score is present" do
      mail = UserNotifications.account_deleted("user@example.com", reviewable)

      expect(mail.body).to include(I18n.t("flag_reasons.spam"))
      expect(mail.body).to_not include(I18n.t("flag_reasons.illegal"))
    end

    it "falls back to the flag's description for custom flags" do
      custom_flag =
        Fabricate(
          :flag,
          name_key: "custom_delete_flag",
          description: "This is a custom deletion reason.",
          applies_to: %w[Post],
        )

      Fabricate(:reviewable_score, reviewable: reviewable, reviewable_score_type: custom_flag.id)
      reviewable.reload

      mail = UserNotifications.account_deleted("user@example.com", reviewable)

      expect(mail.body).to include(custom_flag.description)
      expect(mail.body).to_not include(I18n.t("flag_reasons.spam"))
    end
  end

  describe ".account_associated" do
    it "names the provider the account was linked to" do
      mail = UserNotifications.account_associated(user, provider_name: "Google")

      expect(mail.to).to contain_exactly(user.email)
      expect(mail.subject).to include(
        I18n.t("user_notifications.account_associated.title", locale: :en),
      )
      expect(mail.body.encoded).to include("A Google account was just linked")
    end
  end

  describe ".account_suspended" do
    fab!(:user_history) { Fabricate(:user_history, action: UserHistory.actions[:suspend_user]) }

    context "when the dsa_reporting_enabled site setting is enabled" do
      before do
        enable_dsa_reporting
        SiteSetting.dsa_moderation_appeal_email = "appeals@example.com"
      end

      it "includes appeal instructions for temporary and permanent suspensions without a reviewable" do
        [1.day.from_now, 1000.years.from_now].each do |deadline|
          user.suspended_till = deadline

          mail = UserNotifications.account_suspended(user, user_history:)

          expect(mail.body.decoded).to include(
            "To appeal this decision, contact appeals@example.com",
          )
        end
      end
    end

    it "adds the suspended_till date in user's timezone" do
      user.user_option.timezone = "Asia/Tbilisi" # GMT+4
      user.suspended_till = DateTime.parse("May 25, 2020, 12:00pm")

      mail = UserNotifications.account_suspended(user, { user_history: user_history })

      expect(mail.body).to include("May 25, 2020,  4:00pm (UTC+04:00)")
    end

    it "uses the offset at the suspension end date across daylight saving changes" do
      user.user_option.timezone = "America/New_York"

      {
        "2027-01-15T17:00:00Z" => "UTC-05:00",
        "2027-07-15T17:00:00Z" => "UTC-04:00",
      }.each do |deadline, offset|
        user.suspended_till = Time.iso8601(deadline)
        email = UserNotifications.account_suspended(user, user_history:)
        expect(email.body.decoded).to include(offset)
      end
    end

    it "falls back to UTC for an unrecognized timezone" do
      user.user_option.timezone = "Not/A_Timezone"
      user.suspended_till = Time.iso8601("2027-01-15T17:00:00Z")

      email = UserNotifications.account_suspended(user, user_history:)

      expect(email.body.decoded).to include("UTC+00:00")
    end

    it "uses the recipient locale and customized date format" do
      SiteSetting.allowed_user_locales = "all"
      user.locale = "fr"
      user.user_option.timezone = "Asia/Kolkata"
      user.suspended_till = Time.iso8601("2027-01-15T12:00:00Z")
      TranslationOverride.upsert!(:fr, "time.formats.long", "%d/%m/%Y à %H:%M")

      email = UserNotifications.account_suspended(user, user_history:)

      expect(email.body.decoded).to include("15/01/2027 à 17:30 (UTC+05:30)")
    end

    it "keeps permanent suspensions free of an expiry date" do
      user.suspended_till = 1000.years.from_now

      email = UserNotifications.account_suspended(user, user_history:)

      expect(email.body.decoded).to include("your account has been suspended.")
      expect(email.body.decoded).not_to include("UTC")
    end

    context "when user doesn't have timezone set" do
      before { user.user_option.timezone = nil }

      it "doesn't raise error" do
        expect { UserNotifications.account_suspended(user) }.not_to raise_error
      end

      it "adds the suspended_till date in UTC" do
        date = "May 25, 2020, 12:00pm"
        user.suspended_till = DateTime.parse(date)

        mail = UserNotifications.account_suspended(user, { user_history: user_history })

        expect(mail.body).to include("#{date} (UTC+00:00)")
      end
    end

    context "when user timezone is blank" do
      before { user.user_option.timezone = "" }

      it "doesn't raise error" do
        expect { UserNotifications.account_suspended(user) }.not_to raise_error
      end

      it "adds the suspended_till date in UTC" do
        date = "May 25, 2020, 12:00pm"
        user.suspended_till = DateTime.parse(date)

        mail = UserNotifications.account_suspended(user, { user_history: user_history })

        expect(mail.body).to include("#{date} (UTC+00:00)")
      end
    end
  end

  describe ".signup_after_reject" do
    context "when the dsa_reporting_enabled site setting is enabled" do
      before do
        enable_dsa_reporting
        SiteSetting.dsa_moderation_appeal_email = "appeals@example.com"
      end

      it "includes the DSA appeal address in signup rejection emails" do
        mail = UserNotifications.signup_after_reject(user, reject_reason: "Account not approved.")

        expect(mail.body.decoded).to include("To appeal this decision, contact appeals@example.com")
      end
    end
  end

  describe "improved email subject templates" do
    def assert_improved_template_format(base_key)
      original = I18n.t("user_notifications.#{base_key}.subject_template")
      improved = I18n.t("user_notifications.#{base_key}.subject_template_improved")

      # subject changed from "[Discourse] my topic title" to "Discourse: my topic title"
      expect(original).to include("[%{email_prefix}]")
      expect(improved).to include("%{email_prefix}:")
      expect(improved).not_to match(/\[.*\]/)
    end

    describe "notification email templates" do
      it "has improved version for user_replied" do
        assert_improved_template_format("user_replied")
      end

      it "has improved version for user_replied_pm" do
        assert_improved_template_format("user_replied_pm")
      end

      it "has improved version for user_quoted" do
        assert_improved_template_format("user_quoted")
      end

      it "has improved version for user_mentioned" do
        assert_improved_template_format("user_mentioned")
      end

      it "has improved version for user_mentioned_pm" do
        assert_improved_template_format("user_mentioned_pm")
      end

      it "has improved version for user_posted" do
        assert_improved_template_format("user_posted")
      end

      it "has improved version for user_posted_pm" do
        assert_improved_template_format("user_posted_pm")
      end
    end

    describe "account-related email templates" do
      it "has improved version for account_exists without email_prefix" do
        improved = I18n.t("user_notifications.account_exists.subject_template_improved")

        expect(improved).not_to include("%{email_prefix}")
      end

      it "has improved version for account_suspended without email_prefix" do
        improved = I18n.t("user_notifications.account_suspended.subject_template_improved")

        expect(improved).not_to include("%{email_prefix}")
      end
    end
  end
end
