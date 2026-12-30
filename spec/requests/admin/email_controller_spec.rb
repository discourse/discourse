# frozen_string_literal: true

RSpec.describe Admin::EmailController do
  fab!(:admin)
  fab!(:other_admin, :admin)
  fab!(:secondary_email) { Fabricate(:secondary_email, user: admin) }
  fab!(:draft_theme) do
    Fabricate(:theme, user_selectable: false).tap do |theme|
      theme.set_field(
        target: :email,
        name: "header",
        value: "<header>Draft preview branding %{missing.notice}</header>",
      )
      theme.save!
    end
  end
  fab!(:moderator)
  fab!(:user)

  shared_examples "restricted and rate-limited admin email sends" do
    it "enforces single-recipient and self-only address restrictions" do
      [
        [admin.email, "outsider@example.com"],
        "#{admin.email}, outsider@example.com",
      ].each do |recipient|
        expect do
          post email_send_path, params: email_send_params.merge(recipient_parameter => recipient)
        end.not_to change { ActionMailer::Base.deliveries.size }
        expect(response.status).to eq(400)
      end

      SiteSetting.restrict_admin_email_test_sends_to_self = true

      [admin.email.upcase, " #{secondary_email.email} "].each do |recipient|
        post email_send_path, params: email_send_params.merge(recipient_parameter => recipient)

        expect(response.status).to eq(200)
        expect(ActionMailer::Base.deliveries.last.to.map(&:downcase)).to contain_exactly(
          recipient.strip.downcase,
        )
      end

      [user.email, other_admin.email, "#{admin.email}, #{user.email}"].each do |recipient|
        expect do
          post email_send_path, params: email_send_params.merge(recipient_parameter => recipient)
        end.not_to change { ActionMailer::Base.deliveries.size }

        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"].join).to include(
          I18n.t("email_settings.test_email_restricted"),
        )
      end
      expect do
        post email_send_path,
             params: email_send_params.merge(recipient_parameter => [admin.email, user.email])
      end.not_to change { ActionMailer::Base.deliveries.size }
      expect(response.status).to eq(400)
    end

    it "limits each administrator to ten sends per minute" do
      request_params = email_send_params.merge(recipient_parameter => admin.email)
      RateLimiter.enable
      limiter = RateLimiter.new(admin, rate_limit_key, 10, 1.minute, apply_limit_to_staff: true)
      9.times { limiter.performed! }

      expect { post email_send_path, params: request_params }.to change {
        ActionMailer::Base.deliveries.size
      }.by(1)
      expect(response.status).to eq(200)

      expect { post email_send_path, params: request_params }.not_to change {
        ActionMailer::Base.deliveries.size
      }
      expect(response.status).to eq(429)
    ensure
      RateLimiter.disable
    end
  end

  describe "#server_settings" do
    context "when logged in as an admin" do
      before do
        sign_in(admin)
        Admin::EmailController
          .any_instance
          .expects(:action_mailer_settings)
          .returns(username: "username", password: "secret")
      end

      it "does not include the password in the response" do
        get "/admin/email/server-settings.json"
        mail_settings = response.parsed_body["settings"]

        expect(mail_settings.select { |setting| setting["name"] == "password" }).to be_empty
      end
    end

    shared_examples "email settings inaccessible" do
      it "denies access with a 404 response" do
        get "/admin/email/server-settings.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["settings"]).to be_nil
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "email settings inaccessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "email settings inaccessible"
    end
  end

  describe "#smtp_should_reject" do
    before { sign_in(admin) }

    it "does not reject with no params" do
      get "/admin/email/smtp_should_reject.json"
      expect(response.status).to eq(200)
      result = response.parsed_body

      expect(result["reject"]).to be false
    end

    it "does not reject with blank to/from" do
      get "/admin/email/smtp_should_reject.json", params: { from: "", to: "" }
      expect(response.status).to eq(200)
      result = response.parsed_body

      expect(result["reject"]).to be false
    end

    it "does not reject with blank to" do
      get "/admin/email/smtp_should_reject.json", params: { from: "bilbo@shire.net", to: "" }
      expect(response.status).to eq(200)
      result = response.parsed_body

      expect(result["reject"]).to be false
    end

    it "does not reject with blank from" do
      get "/admin/email/smtp_should_reject.json", params: { from: "", to: "frodo@shire.net" }
      expect(response.status).to eq(200)
      result = response.parsed_body

      expect(result["reject"]).to be false
    end

    it "does not reject with to/from specified" do
      get "/admin/email/smtp_should_reject.json",
          params: {
            from: "bilbo@shire.net",
            to: "frodo@shire.net",
          }
      expect(response.status).to eq(200)
      result = response.parsed_body

      expect(result["reject"]).to be false
    end
  end

  describe "#test" do
    context "when logged in as an admin" do
      let(:email_send_path) { "/admin/email/test.json" }
      let(:recipient_parameter) { :email_address }
      let(:email_send_params) { {} }
      let(:rate_limit_key) { "admin-email-test-send" }

      before { sign_in(admin) }

      include_examples "restricted and rate-limited admin email sends"

      it "raises an error without the email parameter" do
        post "/admin/email/test.json"
        expect(response.status).to eq(400)
      end

      context "with an email address" do
        it "enqueues a test email job" do
          post "/admin/email/test.json", params: { email_address: "eviltrout@test.domain" }

          expect(response.status).to eq(200)
          expect(ActionMailer::Base.deliveries.map(&:to).flatten).to include(
            "eviltrout@test.domain",
          )
        end
      end

      context "with SiteSetting.disable_emails" do
        fab!(:eviltrout, :evil_trout)
        fab!(:admin)

        it 'bypasses disable when setting is "yes"' do
          SiteSetting.disable_emails = "yes"
          post "/admin/email/test.json", params: { email_address: admin.email }

          expect(ActionMailer::Base.deliveries.first.to).to contain_exactly(admin.email)

          incoming = response.parsed_body
          expect(incoming["sent_test_email_message"]).to eq(I18n.t("admin.email.sent_test"))
        end

        it 'bypasses disable when setting is "non-staff"' do
          SiteSetting.disable_emails = "non-staff"

          post "/admin/email/test.json", params: { email_address: eviltrout.email }

          expect(ActionMailer::Base.deliveries.first.to).to contain_exactly(eviltrout.email)

          incoming = response.parsed_body
          expect(incoming["sent_test_email_message"]).to eq(I18n.t("admin.email.sent_test"))
        end

        it 'works when setting is "no"' do
          SiteSetting.disable_emails = "no"

          post "/admin/email/test.json", params: { email_address: eviltrout.email }

          expect(ActionMailer::Base.deliveries.first.to).to contain_exactly(eviltrout.email)

          incoming = response.parsed_body
          expect(incoming["sent_test_email_message"]).to eq(I18n.t("admin.email.sent_test"))
        end
      end
    end

    shared_examples "email tests not allowed" do
      it "prevents email tests with a 404 response" do
        post "/admin/email/test.json", params: { email_address: "eviltrout@test.domain" }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "email tests not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "email tests not allowed"
    end
  end

  describe "#preview_types" do
    it "returns the message, template, and branding theme catalogs to admins" do
      sign_in(admin)

      get "/admin/email/preview-types.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["message_types"]).to include(
        "id" => "password_reset",
        "title" => I18n.t("admin_js.admin.email.preview_types.password_reset"),
      )
      expect(response.parsed_body["email_templates"]).to include(
        "id" => "system_messages.backup_failed",
        "title" => I18n.t("system_messages.backup_failed.title"),
      )
      expect(response.parsed_body["branding_themes"]).to include(
        "id" => draft_theme.id,
        "title" => draft_theme.name,
      )
    end

    it "denies access to non-admins" do
      sign_in(user)

      get "/admin/email/preview-types.json"

      expect(response.status).to eq(404)
    end
  end

  describe "#preview_redirect" do
    it "redirects legacy page loads while preserving the query string and subfolder" do
      sign_in(admin)

      get "/admin/email/preview-digest",
          params: {
            email_type: "password_reset",
            locale: "fr",
            theme_id: "25",
          }

      expect(response.status).to eq(301)
      location = URI(response.location)
      expect(location.path).to eq("/admin/email/preview")
      expect(Rack::Utils.parse_query(location.query)).to eq(
        "email_type" => "password_reset",
        "locale" => "fr",
        "theme_id" => "25",
      )

      set_subfolder "/forum"
      get "/admin/email/preview-digest"

      expect(response).to redirect_to("#{Discourse.base_url}/admin/email/preview")
    end
  end

  describe "#preview" do
    it "routes direct page loads for admins and hides the route from non-admins" do
      CurrentUser.stubs(:lookup_from_env).returns(admin)
      expect(Rails.application.routes.recognize_path("/admin/email/preview", method: :get)).to eq(
        controller: "admin/email",
        action: "preview",
      )

      CurrentUser.stubs(:lookup_from_env).returns(user)
      expect {
        Rails.application.routes.recognize_path("/admin/email/preview", method: :get)
      }.to raise_error(ActionController::RoutingError)
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns a 400 for missing or invalid preview parameters" do
        [
          {},
          { last_seen_at: 1.week.ago, username: "somerandomeusername" },
          { username: admin.username, email_type: ["signup"] },
          { last_seen_at: 1.week.ago, username: admin.username, locale: "unsupported" },
          { username: admin.username, email_type: "test_email", theme_id: 0 },
        ].each do |params|
          get "/admin/email/preview.json", params: params
          expect(response.status).to eq(400)
        end
      end

      it "returns an empty preview for an empty digest on current and legacy JSON routes" do
        %w[/admin/email/preview.json /admin/email/preview-digest.json].each do |path|
          get path, params: { last_seen_at: 1.week.ago, username: admin.username }

          expect(response.status).to eq(200)
          expect(response.parsed_body).to eq(
            "subject" => nil,
            "html_content" => "",
            "text_content" => "",
          )
        end
      end

      it "forwards email_type, locale, and draft theme_id without creating credentials" do
        expect do
          get "/admin/email/preview.json",
              params: {
                username: admin.username,
                email_type: "password_reset",
                locale: "fr",
                theme_id: draft_theme.id,
              }
        end.not_to change { EmailToken.count }

        expect(response.status).to eq(200)
        expect(response.parsed_body["missing_translations"]).to eq(["missing.notice"])
        expect(response.parsed_body["subject"]).to be_present
        expect(response.parsed_body.values_at("html_content", "text_content")).to all(
          include(
            "Draft preview branding",
            "/u/password-reset/#{Email::Preview::PASSWORD_RESET_TOKEN}",
          ),
        )
        expect(response.parsed_body["text_content"]).to include(
          I18n.t(
            "user_notifications.forgot_password.text_body_template",
            locale: :fr,
            site_name: SiteSetting.title,
            base_url: Discourse.base_url,
            email_token: Email::Preview::PASSWORD_RESET_TOKEN,
          ),
        )
      end

      it "does not turn a post attribute into executable HTML" do
        attacker = Fabricate(:user, trust_level: TrustLevel[1])
        payload =
          '<a class="hashtag-cooked" data-slug="&lt;img src=x onerror=alert(1)&gt;">ignored</a>'

        freeze_time 1.day.ago do
          sign_in(attacker)
          post "/posts.json", params: { title: "Attacker-created topic", raw: payload }
          expect(response.status).to eq(200)
        end

        sign_in(admin)
        get "/admin/email/preview.json",
            params: {
              last_seen_at: 1.week.ago,
              username: admin.username,
            }

        expect(response.status).to eq(200)
        preview = Nokogiri::HTML5.parse(response.parsed_body["html_content"])
        expect(preview.at_css("img[onerror='alert(1)']")).to be_nil
      end
    end

    shared_examples "preview digest inaccessible" do
      it "denies access with a 404 response" do
        get "/admin/email/preview.json",
            params: {
              last_seen_at: 1.week.ago,
              username: moderator.username,
            }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "preview digest inaccessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "preview digest inaccessible"
    end
  end

  describe "#send_preview" do
    context "when logged in as an admin" do
      let(:email_send_path) { "/admin/email/send-preview.json" }
      let(:recipient_parameter) { :email }
      let(:email_send_params) { { username: user.username, email_type: "test_email" } }
      let(:rate_limit_key) { "admin-email-preview-send" }

      before { sign_in(admin) }

      include_examples "restricted and rate-limited admin email sends"

      it "rejects sending an empty digest" do
        post "/admin/email/send-preview.json",
             params: {
               last_seen_at: 1.week.ago,
               username: admin.username,
               email: admin.email,
             }
        expect(response.status).to eq(422)
      end

      it "enforces disable_emails settings including trimmed staff-only recipients" do
        SiteSetting.disable_emails = "yes"
        %w[admin_login test_email template:system_messages.backup_failed].each do |email_type|
          expect do
            post "/admin/email/send-preview.json",
                 params: {
                   username: admin.username,
                   email: admin.email,
                   email_type:,
                 }
          end.not_to change { ActionMailer::Base.deliveries.length }
          expect(response.status).to eq(422)
        end

        SiteSetting.disable_emails = "non-staff"
        expect do
          post "/admin/email/send-preview.json",
               params: {
                 username: user.username,
                 email: user.email,
                 email_type: "test_email",
               }
        end.not_to change { ActionMailer::Base.deliveries.length }
        expect(response.status).to eq(422)

        post "/admin/email/send-preview.json",
             params: {
               username: user.username,
               email: " #{admin.email} ",
               email_type: "test_email",
             }
        expect(response.status).to eq(200)
        expect(ActionMailer::Base.deliveries.last.to).to contain_exactly(admin.email)
      end

      it "returns the reason when SMTP rejects a preview" do
        reason = "550 Mailbox unavailable"
        Mail::TestMailer
          .any_instance
          .stubs(:deliver!)
          .raises(Net::SMTPFatalError.new(nil, message: reason))

        post "/admin/email/send-preview.json",
             params: {
               username: user.username,
               email: admin.email,
               email_type: "test_email",
             }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(reason)
      end

      it "sends draft theme branding in the requested locale without mutating settings or tokens" do
        default_theme_id = SiteSetting.default_theme_id

        expect do
          post "/admin/email/send-preview.json",
               params: {
                 username: admin.username,
                 email: admin.email,
                 email_type: "password_reset",
                 locale: "ar",
                 theme_id: draft_theme.id,
               }
        end.not_to change { EmailToken.count }

        expect(response.status).to eq(200)
        message = ActionMailer::Base.deliveries.last
        expect([message.html_part.body.decoded, message.text_part.body.decoded]).to all(
          include(
            "Draft preview branding",
            "/u/password-reset/#{Email::Preview::PASSWORD_RESET_TOKEN}",
          ),
        )
        doc = Nokogiri::HTML5.parse(message.html_part.decoded)
        expect(doc.at_css("html")["lang"]).to eq("ar")
        expect(doc.at_css("body")["dir"]).to eq("rtl")
        expect(doc.at_css("body")["style"]).to include("text-align:right")
        expect(SiteSetting.default_theme_id).to eq(default_theme_id)
        expect(SiteSetting.enable_email_theme_header_and_footer).to eq(false)
      end

      it "delivers digest previews via the canonical and legacy endpoints without unsubscribe links" do
        Fabricate(:topic, created_at: 1.day.ago)
        ActionMailer::Base.deliveries.clear

        expect do
          post "/admin/email/send-preview.json",
               params: {
                 last_seen_at: 1.month.ago,
                 username: user.username,
                 email: "attacker@evil.com",
                 locale: "fr",
               }
        end.not_to change { UnsubscribeKey.count }

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")

        message = ActionMailer::Base.deliveries.last
        expect(message.to).to eq(["attacker@evil.com"])
        rendered_contents = [message.html_part.body.to_s, message.text_part.body.to_s]
        expect(rendered_contents).to all(
          include(I18n.t("user_notifications.digest.new_topics", locale: :fr)),
        )
        expect(rendered_contents).to all(exclude("/email/unsubscribe/"))
        expect(message.header["List-Unsubscribe"].to_s).to be_blank
        expect(message.header["List-Unsubscribe-Post"].to_s).to be_blank

        expect do
          post "/admin/email/send-digest.json",
               params: {
                 last_seen_at: 1.week.ago,
                 username: user.username,
                 email: admin.email,
               }
        end.to change { ActionMailer::Base.deliveries.size }.by(1)

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")
        expect(ActionMailer::Base.deliveries.last.to).to contain_exactly(admin.email)
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "denies test sends" do
        expect do
          post "/admin/email/send-preview.json",
               params: {
                 username: user.username,
                 email: user.email,
                 email_type: "template:test_mailer",
                 locale: "en",
               }
        end.not_to change { ActionMailer::Base.deliveries.length }

        expect(response.status).to eq(404)
      end
    end
  end

  describe "#handle_mail" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns a bad request if neither email parameter is present" do
        post "/admin/email/handle_mail.json"
        expect(response.status).to eq(400)
        expect(response.body).to include("param is missing")
      end

      it "enqueues the email job and warns that email_encoded is preferred" do
        expect_enqueued_with(
          job: :process_email,
          args: {
            mail: email("cc"),
            retry_on_rate_limit: true,
            source: :handle_mail,
          },
        ) { post "/admin/email/handle_mail.json", params: { email: email("cc") } }
        expect(response.status).to eq(200)
        expect(response.body).to eq(
          "warning: the email parameter is deprecated. all POST requests to this route should be sent with a base64 strict encoded email_encoded parameter instead. email has been received and is queued for processing",
        )
      end

      it "decodes the raw email and enqueues the email job" do
        expect_enqueued_with(
          job: :process_email,
          args: {
            mail: email("cc"),
            retry_on_rate_limit: true,
            source: :handle_mail,
          },
        ) do
          post "/admin/email/handle_mail.json",
               params: {
                 email_encoded: Base64.strict_encode64(email("cc")),
               }
        end
        expect(response.status).to eq(200)
        expect(response.body).to eq("email has been received and is queued for processing")
      end

      it "does not look up recipients past the limit when it rejects a message" do
        Jobs.run_immediately!
        SiteSetting.maximum_recipients_per_new_group_email = 3
        allow(Email::Receiver).to receive(:check_address).and_call_original

        addresses = Array.new(10) { |index| "recipient#{index}@bar.com" }

        mail = <<~EMAIL
          From: sender@example.com
          To: #{addresses.join(", ")}
          Subject: Many recipients
          Date: #{Time.current.rfc2822}
          Content-Type: text/plain

          hello
        EMAIL

        post "/admin/email/handle_mail.json",
             params: {
               email_encoded: Base64.strict_encode64(mail),
             }

        expect(response.status).to eq(200)
        expect(IncomingEmail.last.error).to eq("Email::Receiver::TooManyRecipientsError")
        expect(Email::Receiver).not_to have_received(:check_address).with(addresses[3], any_args)
      end

      it "keeps cross-group email references from granting access to private conversations" do
        SiteSetting.email_in = true
        receiving_group =
          Fabricate(
            :group,
            incoming_email: "inbox@example.com",
            allow_unknown_sender_topic_replies: true,
          )
        victim_group = Fabricate(:group, allow_unknown_sender_topic_replies: false)
        private_post = Fabricate(:private_message_post, raw: "Confidential victim conversation")
        private_post.topic.allowed_groups << victim_group
        message_id = "discourse/post/#{private_post.id}@#{Discourse.current_hostname}"
        Fabricate(
          :incoming_email,
          post: private_post,
          topic: private_post.topic,
          message_id: message_id,
          created_via: IncomingEmail.created_via_types[:group_smtp],
        )

        sign_in(user)
        get "/t/#{private_post.topic_id}.json"
        expect(response.status).to eq(404)
        expect(response.body).not_to include(private_post.raw)

        attacker_mail = <<~MAIL
          From: #{user.email}
          To: #{receiving_group.incoming_email}
          Subject: Re: Support request
          Date: #{Time.current.rfc2822}
          Message-ID: <outsider-reply@example.com>
          In-Reply-To: <#{message_id}>
          Content-Type: text/plain; charset=UTF-8

          Please add this reply to the conversation.
        MAIL

        sign_in(admin)
        Jobs.run_immediately!
        post "/admin/email/handle_mail.json",
             params: {
               email_encoded: Base64.strict_encode64(attacker_mail),
             }
        expect(response.status).to eq(200)
        expect(response.body).to eq("email has been received and is queued for processing")

        incoming = IncomingEmail.find_by!(message_id: "outsider-reply@example.com")
        expect(incoming.rejection_message).to be_blank
        expect(incoming.post_id).to be_present

        sign_in(user)
        get "/t/#{private_post.topic_id}.json"
        expect(response.body).not_to include(private_post.raw)
        expect(response.status).to eq(404)
        expect(private_post.topic.topic_allowed_users.exists?(user_id: user.id)).to eq(false)
        expect(private_post.topic.posts.count).to eq(1)
        expect(Post.last.topic.allowed_groups).to contain_exactly(receiving_group)
      end

      it "does not tell a sender about a private conversation they cannot see" do
        SiteSetting.email_in = true
        SiteSetting.enable_smtp = true
        SiteSetting.disallow_reply_by_email_after_days = 90
        Jobs.run_immediately!

        customer = Fabricate(:user, email: "alice@acme-widgets.com")
        support_group =
          Fabricate(
            :smtp_group,
            incoming_email: "support@company.example",
            allow_unknown_sender_topic_replies: false,
          )
        victim_post =
          Fabricate(
            :group_private_message_post,
            user: customer,
            recipients: support_group,
            raw: "Please refund my order, here are the card details.",
            created_at: 100.days.ago,
          )
        victim_post.topic.update_columns(
          title: "Refund for the cancelled order SECRET42 of Acme Widgets",
          created_at: 100.days.ago,
        )
        victim_post.update_columns(created_at: 100.days.ago)

        message_id = "discourse/post/#{victim_post.id}@#{Discourse.current_hostname}"
        Fabricate(
          :incoming_email,
          post: victim_post,
          topic: victim_post.topic,
          user: customer,
          from_address: customer.email,
          to_addresses: support_group.incoming_email,
          message_id: "first-mail@acme-widgets.com",
          created_via: IncomingEmail.created_via_types[:handle_mail],
        )
        Fabricate(
          :incoming_email,
          post: victim_post,
          topic: victim_post.topic,
          user: customer,
          from_address: support_group.email_username,
          to_addresses: customer.email,
          message_id: message_id,
          created_via: IncomingEmail.created_via_types[:group_smtp],
        )

        attacker_mail = <<~MAIL
          From: %@acme-widgets.co
          To: #{support_group.incoming_email}
          Subject: Hello
          Date: #{Time.current.rfc2822}
          Message-ID: <title-probe@acme-widgets.co>
          References: <#{message_id}>
          Content-Type: text/plain; charset=UTF-8

          Hello, is anybody there?
        MAIL

        post "/admin/email/handle_mail.json",
             params: {
               email_encoded: Base64.strict_encode64(attacker_mail),
             }

        expect(response.status).to eq(200)

        attacker = User.find_by_email("%@acme-widgets.co")
        expect(attacker).to be_present
        expect(Guardian.new(attacker).can_see_post?(victim_post)).to eq(false)

        reply_post = IncomingEmail.find_by!(message_id: "title-probe@acme-widgets.co").post
        expect(reply_post).to be_present
        expect(reply_post.topic_id).not_to eq(victim_post.topic_id)
        expect(reply_post.raw).not_to include(victim_post.topic.title)
        expect(reply_post.raw).not_to include(victim_post.topic.url)
      end

      it "does not tell a private conversation's title to a participant's cc recipient" do
        SiteSetting.email_in = true
        SiteSetting.enable_smtp = true
        SiteSetting.disallow_reply_by_email_after_days = 90
        Jobs.run_immediately!

        customer = Fabricate(:user, email: "alice@acme-widgets.com")
        support_group =
          Fabricate(
            :smtp_group,
            incoming_email: "support@company.example",
            allow_unknown_sender_topic_replies: false,
          )
        victim_post =
          Fabricate(
            :group_private_message_post,
            user: customer,
            recipients: support_group,
            raw: "Please refund my order, here are the card details.",
            created_at: 100.days.ago,
          )
        victim_post.topic.update_columns(
          title: "Refund for the cancelled order SECRET42 of Acme Widgets",
          created_at: 100.days.ago,
        )
        victim_post.update_columns(created_at: 100.days.ago)

        message_id = "discourse/post/#{victim_post.id}@#{Discourse.current_hostname}"
        Fabricate(
          :incoming_email,
          post: victim_post,
          topic: victim_post.topic,
          user: customer,
          from_address: support_group.email_username,
          to_addresses: customer.email,
          message_id: message_id,
          created_via: IncomingEmail.created_via_types[:group_smtp],
        )

        participant_mail = <<~MAIL
          From: #{customer.email}
          To: #{support_group.incoming_email}
          Cc: colleague@example.com
          Subject: Re: Refund
          Date: #{Time.current.rfc2822}
          Message-ID: <participant-cc@acme-widgets.com>
          References: <#{message_id}>
          Content-Type: text/plain; charset=UTF-8

          Please keep my colleague in the loop.
        MAIL

        post "/admin/email/handle_mail.json",
             params: {
               email_encoded: Base64.strict_encode64(participant_mail),
             }

        expect(response.status).to eq(200)

        colleague = User.find_by_email("colleague@example.com")
        expect(colleague).to be_present

        reply_post = IncomingEmail.find_by!(message_id: "participant-cc@acme-widgets.com").post
        expect(reply_post.topic_id).not_to eq(victim_post.topic_id)
        expect(reply_post.topic.topic_allowed_users.where(user_id: colleague.id)).to exist
        expect(Guardian.new(colleague).can_see_post?(reply_post)).to eq(true)
        expect(reply_post.raw).not_to include(victim_post.topic.title)
        expect(reply_post.raw).not_to include(victim_post.topic.url)
      end

      it "normalizes invalid UTF-8 bytes before enqueueing" do
        post "/admin/email/handle_mail.json",
             params: {
               email_encoded: Base64.strict_encode64(email("encoding_undefined_conversion")),
             }
        expect(response.status).to eq(200)
        expect(response.body).to eq("email has been received and is queued for processing")
      end

      it "enqueues the email job when the site is archived" do
        SiteSetting.site_archived = true

        expect_enqueued_with(job: :process_email, args: { mail: email("cc") }) do
          post "/admin/email/handle_mail.json",
               params: {
                 email_encoded: Base64.strict_encode64(email("cc")),
               }
        end
        expect(response.status).to eq(200)
      end

      it "bounds the body of a message sent to a group inbox" do
        Jobs.run_immediately!
        SiteSetting.email_in = true
        SiteSetting.max_post_length = 100
        Fabricate(:group, incoming_email: "team@bar.com")

        mail = <<~EMAIL
          From: Someone <someone@example.com>
          To: team@bar.com
          Subject: A very long email
          Date: #{Time.now.rfc2822}
          Content-Type: text/plain; charset=UTF-8

          #{"This body is long enough to exceed the maximum post length. " * 20}
        EMAIL

        expect {
          post "/admin/email/handle_mail.json",
               params: {
                 email_encoded: Base64.strict_encode64(mail),
               }
        }.to change(Post, :count).by(1)

        expect(response.status).to eq(200)
        expect(Post.last.raw.length).to be <= SiteSetting.max_post_length
      end

      context "when a member forwards an email to a category they cannot create topics in" do
        fab!(:member) { Fabricate(:user, email: "mallory@example.com", trust_level: TrustLevel[2]) }
        fab!(:announcements) do
          Fabricate(
            :category,
            name: "Announcements",
            email_in: "announcements@example.com",
            email_in_allow_strangers: false,
          )
        end

        before do
          SiteSetting.email_in = true
          SiteSetting.forwarded_emails_behaviour = "create_replies"
          announcements.set_permissions(everyone: :readonly, staff: :full)
          announcements.save!
          Group.refresh_automatic_groups_for_user!(member)
          Jobs.run_immediately!
        end

        let(:forwarded_email) { <<~EMAIL }
            From: Mallory <mallory@example.com>
            To: announcements@example.com
            Subject: Fwd: The office is closed next week
            Date: Mon, 26 Oct 2026 09:00:00 +0000
            Message-ID: <forwarded-to-category@example.com>
            Content-Type: text/plain; charset=UTF-8

            ---------- Forwarded message ---------
            From: Head Office <head.office@made-up.example>
            Date: Mon, 26 Oct 2026 08:00:00 +0000
            Subject: The office is closed next week
            To: mallory@example.com

            Nobody needs to come in next week.
          EMAIL

        def deliver(raw_email)
          post "/admin/email/handle_mail.json",
               params: {
                 email_encoded: Base64.strict_encode64(raw_email),
               }
          expect(response.status).to eq(200)
        end

        it "does not create the forwarded topic in the category" do
          sign_in(member)
          post "/posts.json",
               params: {
                 title: "The office is closed next week",
                 raw: "Nobody needs to come in next week.",
                 category: announcements.id,
               }
          expect(response.status).to eq(403)

          sign_in(admin)

          expect { deliver(forwarded_email) }.not_to change {
            Topic.where(category_id: announcements.id).count
          }
          expect(IncomingEmail.last.error).to eq("Discourse::InvalidAccess")
        end

        it "creates the forwarded topic when the forwarder can create topics in the category" do
          announcements.set_permissions(
            Group[:everyone] => :readonly,
            Group[:trust_level_2] => :full,
            Group[:staff] => :full,
          )
          announcements.save!
          sign_in(admin)

          expect { deliver(forwarded_email) }.to change {
            Topic.where(category_id: announcements.id).count
          }.by(1)
          expect(Topic.where(category_id: announcements.id).last.first_post.user.email).to eq(
            "head.office@made-up.example",
          )
        end
      end

      context "when a forwarded email from a group mailbox targets a reply key" do
        fab!(:reply_key_owner) { Fabricate(:admin, email: "owner@bar.com") }
        fab!(:team_group) { Fabricate(:group, incoming_email: "team@bar.com") }
        fab!(:private_category) do
          Fabricate(:private_category, group: Fabricate(:group, users: [reply_key_owner, admin]))
        end
        fab!(:private_topic) { Fabricate(:topic, category: private_category, user: admin) }
        fab!(:private_post) { Fabricate(:post, topic: private_topic, user: admin) }
        fab!(:reply_key) do
          Fabricate(
            :post_reply_key,
            user: reply_key_owner,
            post: private_post,
            reply_key: "4f97315cc828096c9cb34c6f1a0d6fe8",
          )
        end

        before do
          SiteSetting.reply_by_email_address = "reply+%{reply_key}@bar.com"
          SiteSetting.manual_polling_enabled = true
          SiteSetting.reply_by_email_enabled = true
          Jobs.run_immediately!
        end

        def build_forwarded_email(extra_headers: "")
          <<~EMAIL
            From: team@bar.com
            To: reply+#{reply_key.reply_key}@bar.com
            Subject: Fwd: Private update
            Date: Mon, 26 Oct 2026 09:00:00 +0000
            Message-ID: <#{SecureRandom.hex(8)}@bar.com>
            #{extra_headers}Content-Type: text/plain; charset=UTF-8

            Forwarded reply body.

            ---------- Forwarded message ---------
            From: Owner <#{reply_key_owner.email}>
            Date: Mon, 26 Oct 2026 08:00:00 +0000
            Subject: Private update
            To: team@bar.com

            Original message body.
          EMAIL
        end

        it "does not create a reply as the embedded user" do
          expect {
            post "/admin/email/handle_mail.json",
                 params: {
                   email_encoded: Base64.strict_encode64(build_forwarded_email),
                 }
          }.not_to change { private_topic.posts.count }

          expect(response.status).to eq(200)
          expect(IncomingEmail.last.from_address).to eq("team@bar.com")
          expect(IncomingEmail.last.error).to eq("Email::Receiver::BadDestinationAddress")
        end

        it "does not queue a reviewable post attributed to the embedded user when email_in_authserv_id is set" do
          SiteSetting.email_in_authserv_id = "mx.example.com"
          raw_email =
            build_forwarded_email(
              extra_headers:
                "Authentication-Results: mx.example.com; dmarc=pass header.from=bar.com\n",
            )

          expect {
            post "/admin/email/handle_mail.json",
                 params: {
                   email_encoded: Base64.strict_encode64(raw_email),
                 }
          }.to not_change { private_topic.posts.count }.and not_change {
                  ReviewableQueuedPost.count
                }

          expect(response.status).to eq(200)
          expect(IncomingEmail.last.from_address).to eq("team@bar.com")
          expect(IncomingEmail.last.error).to eq("Email::Receiver::BadDestinationAddress")
        end
      end
    end

    shared_examples "email handling not allowed" do
      it "prevents email handling with a 404 response" do
        post "/admin/email/handle_mail.json",
             params: {
               email_encoded: Base64.strict_encode64(email("cc")),
             }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "email handling not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "email handling not allowed"
    end
  end

  describe "#advanced_test" do
    let(:email) { <<~EMAIL }
      From: "somebody" <somebody@example.com>
      To: someone@example.com
      Date: Mon, 3 Dec 2018 00:00:00 -0000
      Subject: This is some subject
      Content-Type: text/plain; charset="UTF-8"

      Hello, this is a test!

      ---

      This part should be elided.
    EMAIL

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns parsed email text and elided content" do
        post "/admin/email/advanced-test.json", params: { email: email }

        expect(response.status).to eq(200)
        incoming = response.parsed_body
        expect(incoming["format"]).to eq(1)
        expect(incoming["text"]).to eq("Hello, this is a test!")
        expect(incoming["elided"]).to eq("---\n\nThis part should be elided.")
      end
    end

    shared_examples "advanced email tests not allowed" do
      it "prevents advanced email tests with a 404 response" do
        post "/admin/email/advanced-test.json", params: { email: email }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "advanced email tests not allowed"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "advanced email tests not allowed"
    end
  end
end
