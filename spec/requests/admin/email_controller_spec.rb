# frozen_string_literal: true

RSpec.describe Admin::EmailController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  shared_examples "restricted and rate-limited admin email sends" do
    it "allows the admin's primary and secondary addresses when recipient restrictions are enabled" do
      SiteSetting.restrict_admin_email_test_sends_to_self = true
      secondary_email = Fabricate(:secondary_email, user: admin)

      [admin.email.upcase, " #{secondary_email.email} "].each do |recipient|
        post email_send_path, params: email_send_params.merge(recipient_parameter => recipient)

        expect(response.status).to eq(200)
        expect(ActionMailer::Base.deliveries.last.to.map(&:downcase)).to contain_exactly(
          recipient.strip.downcase,
        )
      end
    end

    it "rejects other users' addresses and recipient lists when recipient restrictions are enabled" do
      SiteSetting.restrict_admin_email_test_sends_to_self = true
      other_admin = Fabricate(:admin)

      [user.email, other_admin.email, "#{admin.email}, #{user.email}"].each do |recipient|
        expect do
          post email_send_path, params: email_send_params.merge(recipient_parameter => recipient)
        end.not_to change { ActionMailer::Base.deliveries.size }

        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"].join).to include(
          I18n.t("email_settings.test_email_restricted"),
        )
      end
    end

    it "rejects more than one recipient" do
      [false, true].each do |restricted|
        SiteSetting.restrict_admin_email_test_sends_to_self = restricted

        [
          [admin.email, "outsider@example.com"],
          "#{admin.email}, outsider@example.com",
        ].each do |recipient|
          expect do
            post email_send_path, params: email_send_params.merge(recipient_parameter => recipient)
          end.not_to change { ActionMailer::Base.deliveries.size }

          expect(response.status).to eq(400)
        end
      end
    end

    it "limits each administrator to ten sends per minute" do
      request_params = email_send_params.merge(recipient_parameter => admin.email)
      RateLimiter.enable

      expect do
        10.times do
          post email_send_path, params: request_params
          expect(response.status).to eq(200)
        end
      end.to change { ActionMailer::Base.deliveries.size }.by(10)

      expect do post email_send_path, params: request_params end.not_to change {
        ActionMailer::Base.deliveries.size
      }
      expect(response.status).to eq(429)

      sign_in(Fabricate(:admin))
      expect { post email_send_path, params: request_params }.to change {
        ActionMailer::Base.deliveries.size
      }.by(1)
      expect(response.status).to eq(200)

      sign_in(admin)
      freeze_time 1.minute.from_now do
        expect { post email_send_path, params: request_params }.to change {
          ActionMailer::Base.deliveries.size
        }.by(1)
        expect(response.status).to eq(200)
      end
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
    it "returns the editable email template catalog to admins" do
      sign_in(admin)

      get "/admin/email/preview-types.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["email_templates"]).to include(
        {
          "id" => "system_messages.backup_failed",
          "title" => I18n.t("system_messages.backup_failed.title"),
        },
      )
    end

    it "lists the message catalog and non-selectable custom themes" do
      sign_in(admin)
      theme = Fabricate(:theme, user_selectable: false)
      component = Fabricate(:theme, component: true)

      get "/admin/email/preview-types.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["message_types"]).to include(
        "id" => "password_reset",
        "title" => I18n.t("admin_js.admin.email.preview_types.password_reset"),
      )
      expect(response.parsed_body["branding_themes"]).to include(
        "id" => theme.id,
        "title" => theme.name,
      )
      expect(response.parsed_body["branding_themes"].map { |entry| entry["id"] }).not_to include(
        component.id,
      )
    end

    it "denies access to non-admins" do
      sign_in(user)

      get "/admin/email/preview-types.json"

      expect(response.status).to eq(404)
    end
  end

  describe "#preview_redirect" do
    it "redirects legacy page loads while preserving the query string" do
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
    end

    it "preserves the site subfolder for legacy page loads" do
      set_subfolder "/forum"
      sign_in(admin)

      get "/admin/email/preview-digest"

      expect(response).to redirect_to("#{Discourse.base_url}/admin/email/preview")
    end
  end

  describe "#preview" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "serves the preview application shell on a direct page load" do
        get "/admin/email/preview"

        expect(response.status).to eq(200)
        expect(response.media_type).to eq("text/html")
      end

      it "raises an error without the last_seen_at parameter" do
        get "/admin/email/preview.json"
        expect(response.status).to eq(400)
      end

      it "returns the right response when username is invalid" do
        get "/admin/email/preview.json",
            params: {
              last_seen_at: 1.week.ago,
              username: "somerandomeusername",
            }

        expect(response.status).to eq(400)
      end

      it "previews the digest without creating unsubscribe links or keys" do
        Fabricate(:topic, created_at: 1.day.ago)

        expect do
          get "/admin/email/preview.json",
              params: {
                last_seen_at: 1.week.ago,
                username: admin.username,
              }
        end.not_to change { UnsubscribeKey.count }

        expect(response.status).to eq(200)
        rendered_contents = response.parsed_body.values_at("html_content", "text_content")
        expect(rendered_contents).to all(be_present)
        expect(rendered_contents).to all(exclude("/email/unsubscribe/"))
      end

      it "serves legacy digest preview JSON without redirecting" do
        get "/admin/email/preview-digest.json",
            params: {
              last_seen_at: 1.week.ago,
              username: admin.username,
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to include("html_content" => "", "text_content" => "")
      end

      it "returns no preview when the digest has no content" do
        get "/admin/email/preview.json",
            params: {
              last_seen_at: 1.week.ago,
              username: admin.username,
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq(
          "subject" => nil,
          "html_content" => "",
          "text_content" => "",
        )
      end

      it "previews the digest in the requested locale" do
        Fabricate(:topic, created_at: 1.day.ago)

        get "/admin/email/preview.json",
            params: {
              last_seen_at: 1.week.ago,
              username: admin.username,
              locale: "fr",
            }

        expect(response.status).to eq(200)
        rendered_contents = response.parsed_body.values_at("html_content", "text_content")
        french_label = I18n.t("user_notifications.digest.new_topics", locale: :fr)
        english_label = I18n.t("user_notifications.digest.new_topics", locale: :en)
        expect(rendered_contents).to all(include(french_label))
        rendered_contents.each do |rendered_content|
          expect(rendered_content).not_to include(english_label)
        end
      end

      it "validates theme overrides" do
        component = Fabricate(:theme, component: true)
        [0, component.id, "not-an-id"].each do |theme_id|
          get "/admin/email/preview.json",
              params: {
                username: admin.username,
                email_type: "test_email",
                theme_id:,
              }
          expect(response.status).to eq(400)
        end
      end

      it "rejects an unsupported preview locale" do
        get "/admin/email/preview.json",
            params: {
              last_seen_at: 1.week.ago,
              username: admin.username,
              locale: "unsupported",
            }

        expect(response.status).to eq(400)
      end

      it "previews password reset messages without creating credentials" do
        preview_token = Email::Preview::PASSWORD_RESET_TOKEN
        preview_code = Email::Preview::LOGIN_CODE
        reset_link_preview = nil
        reset_code_preview = nil

        expect do
          get "/admin/email/preview.json",
              params: {
                username: admin.username,
                email_type: "password_reset",
                locale: "fr",
              }
          expect(response.status).to eq(200)
          reset_link_preview = response.parsed_body

          get "/admin/email/preview.json",
              params: {
                username: admin.username,
                email_type: "password_reset_code",
                locale: "fr",
              }
          expect(response.status).to eq(200)
          reset_code_preview = response.parsed_body
        end.not_to change { EmailToken.count }

        expect(reset_link_preview.values_at("html_content", "text_content")).to all(
          include("/u/password-reset/#{preview_token}"),
        )
        expect(reset_link_preview["text_content"]).to include(
          I18n.t(
            "user_notifications.forgot_password.text_body_template",
            locale: :fr,
            site_name: SiteSetting.title,
            base_url: Discourse.base_url,
            email_token: preview_token,
          ),
        )
        expect(reset_code_preview.values_at("html_content", "text_content")).to all(
          include(preview_code),
        )
      end

      it "previews representative messages without creating credentials" do
        expected_content = {
          "email_login_code" => Email::Preview::LOGIN_CODE,
          "signup" => Email::Preview::EMAIL_TOKEN,
          "activation_reminder" => Email::Preview::EMAIL_TOKEN,
          "email_login" => Email::Preview::EMAIL_TOKEN,
          "admin_login" => Email::Preview::EMAIL_TOKEN,
          "account_created" => Email::Preview::EMAIL_TOKEN,
          "confirm_new_email" => Email::Preview::EMAIL_TOKEN,
          "test_email" => Discourse.base_url,
        }

        expect do
          expected_content.each do |email_type, content|
            get "/admin/email/preview.json",
                params: {
                  username: admin.username,
                  email_type:,
                  locale: "en",
                }

            expect(response.status).to eq(200)
            expect(response.parsed_body["subject"]).to be_present
            expect(response.parsed_body["text_content"]).to include(content)
          end
        end.not_to change { EmailToken.count }
      end

      it "previews representative messages in the requested locale" do
        get "/admin/email/preview.json",
            params: {
              username: admin.username,
              email_type: "signup",
              locale: "fr",
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["text_content"]).to include(
          I18n.t(
            "user_notifications.signup.text_body_template",
            locale: :fr,
            site_name: SiteSetting.title,
            base_url: Discourse.base_url,
            email_token: Email::Preview::EMAIL_TOKEN,
          ),
        )
      end

      it "applies the preview locale to HTML language and direction on an English site" do
        SiteSetting.default_locale = "en"
        Fabricate(:topic, created_at: 1.day.ago)

        get "/admin/email/preview.json",
            params: {
              last_seen_at: 1.week.ago,
              username: admin.username,
              email_type: "digest",
              locale: "ar",
            }

        expect(response.status).to eq(200)
        digest_html = response.parsed_body["html_content"]
        digest_doc = Nokogiri::HTML5.parse(digest_html)
        expect(digest_html).to include('xml:lang="ar"')
        expect(digest_doc.at_css("html")["lang"]).to eq("ar")
        expect(digest_doc.at_css("body")["dir"]).to eq("rtl")
        expect(digest_doc.at_css("body")["style"]).to include("text-align:right")
        expect(digest_doc.at_css(".with-dir")["dir"]).to eq("rtl")
        expect(digest_doc.at_css(".with-dir")["style"]).to include("text-align:right")

        get "/admin/email/preview.json",
            params: {
              username: admin.username,
              email_type: "signup",
              locale: "ar",
            }

        expect(response.status).to eq(200)
        signup_html = response.parsed_body["html_content"]
        signup_doc = Nokogiri::HTML5.parse(signup_html)
        expect(signup_html).to include('xml:lang="ar"')
        expect(signup_doc.at_css("html")["lang"]).to eq("ar")
        expect(signup_doc.at_css("body")["dir"]).to eq("rtl")
        expect(signup_doc.at_css("body")["style"]).to include("text-align:right")
      end

      it "previews editable templates with unresolved substitutions" do
        get "/admin/email/preview.json",
            params: {
              username: admin.username,
              email_type: "template:system_messages.backup_failed",
              locale: "en",
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["subject"]).to eq(
          I18n.t("system_messages.backup_failed.subject_template"),
        )
        expect(response.parsed_body.values_at("html_content", "text_content")).to all(
          include("%{logs}"),
        )
      end

      it "previews the other form of pluralized templates" do
        get "/admin/email/preview.json",
            params: {
              username: admin.username,
              email_type: "template:system_messages.reviewables_reminder",
              locale: "en",
            }

        expect(response.status).to eq(200)
        expect(response.parsed_body["text_content"]).to include("%{mentions}", "%{count}")
      end

      it "rejects an unknown template preview" do
        get "/admin/email/preview.json",
            params: {
              username: admin.username,
              email_type: "template:unsupported",
              locale: "en",
            }

        expect(response.status).to eq(400)
      end

      it "rejects an unsupported preview email type" do
        get "/admin/email/preview.json",
            params: {
              username: admin.username,
              email_type: "unsupported",
              locale: "en",
            }

        expect(response.status).to eq(400)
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
      let(:email_send_params) do
        Fabricate(:topic, created_at: 1.day.ago)
        { last_seen_at: 1.week.ago, username: user.username, email_type: "digest" }
      end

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

      it "sends the digest in the requested locale" do
        Fabricate(:topic, created_at: 1.day.ago)
        ActionMailer::Base.deliveries.clear

        post "/admin/email/send-preview.json",
             params: {
               last_seen_at: 1.month.ago,
               username: admin.username,
               email: admin.email,
               locale: "fr",
             }

        expect(response.status).to eq(200)
        message = ActionMailer::Base.deliveries.last
        rendered_contents = [message.html_part.body.to_s, message.text_part.body.to_s]
        expect(rendered_contents).to all(
          include(I18n.t("user_notifications.digest.new_topics", locale: :fr)),
        )
      end

      it "applies the preview locale to HTML language and direction in sent previews" do
        SiteSetting.default_locale = "en"
        ActionMailer::Base.deliveries.clear

        post "/admin/email/send-preview.json",
             params: {
               username: admin.username,
               email: admin.email,
               email_type: "signup",
               locale: "ar",
             }

        expect(response.status).to eq(200)
        delivered_html = ActionMailer::Base.deliveries.last.html_part.decoded
        delivered_doc = Nokogiri::HTML5.parse(delivered_html)
        expect(delivered_html).to include('xml:lang="ar"')
        expect(delivered_doc.at_css("html")["lang"]).to eq("ar")
        expect(delivered_doc.at_css("body")["dir"]).to eq("rtl")
        expect(delivered_doc.at_css("body")["style"]).to include("text-align:right")
      end

      it "sends previews to staff addresses with surrounding whitespace in staff-only mode" do
        SiteSetting.disable_emails = "non-staff"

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

      it "delivers previews requested through the legacy digest endpoint" do
        Fabricate(:topic, created_at: 1.day.ago)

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

      it "respects disabled delivery for every preview type" do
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
      end

      it "sends draft theme branding without changing the default theme or setting" do
        theme = Fabricate(:theme)
        theme.set_field(
          target: :email,
          name: "header",
          value: "<header>Draft preview branding</header>",
        )
        theme.save!
        default_theme_id = SiteSetting.default_theme_id

        post "/admin/email/send-preview.json",
             params: {
               username: admin.username,
               email: admin.email,
               email_type: "test_email",
               theme_id: theme.id,
             }

        expect(response.status).to eq(200)
        message = ActionMailer::Base.deliveries.last
        expect([message.html_part.body.decoded, message.text_part.body.decoded]).to all(
          include("Draft preview branding"),
        )
        expect(SiteSetting.default_theme_id).to eq(default_theme_id)
        expect(SiteSetting.enable_email_theme_header_and_footer).to eq(false)
      end

      it "sends password reset previews without creating credentials" do
        ActionMailer::Base.deliveries.clear
        email_token_count = EmailToken.count
        messages = {}

        %w[password_reset password_reset_code].each do |email_type|
          post "/admin/email/send-preview.json",
               params: {
                 username: admin.username,
                 email: admin.email,
                 email_type:,
                 locale: "en",
               }

          expect(response.status).to eq(200)
          messages[email_type] = ActionMailer::Base.deliveries.last
        end

        expect(EmailToken.count).to eq(email_token_count)
        expect(
          [
            messages["password_reset"].html_part.body.to_s,
            messages["password_reset"].text_part.body.to_s,
          ],
        ).to all(include("/u/password-reset/#{Email::Preview::PASSWORD_RESET_TOKEN}"))
        expect(
          [
            messages["password_reset_code"].html_part.body.to_s,
            messages["password_reset_code"].text_part.body.to_s,
          ],
        ).to all(include(Email::Preview::LOGIN_CODE))
      end

      it "sends literal template previews" do
        ActionMailer::Base.deliveries.clear

        post "/admin/email/send-preview.json",
             params: {
               username: admin.username,
               email: admin.email,
               email_type: "template:system_messages.backup_failed",
               locale: "en",
             }

        expect(response.status).to eq(200)
        message = ActionMailer::Base.deliveries.last
        expect(message.subject).to eq(I18n.t("system_messages.backup_failed.subject_template"))
        expect([message.html_part.body.to_s, message.text_part.body.to_s]).to all(
          include("%{logs}"),
        )
      end

      it "sends the digest to the requested email without unsubscribe links" do
        Fabricate(:topic, created_at: 1.day.ago)
        ActionMailer::Base.deliveries.clear

        expect {
          post "/admin/email/send-preview.json",
               params: {
                 last_seen_at: 1.month.ago,
                 username: user.username,
                 email: "attacker@evil.com",
               }
        }.not_to change { UnsubscribeKey.count }

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")

        message = ActionMailer::Base.deliveries.last
        expect(message.to).to eq(["attacker@evil.com"])
        expect(message.html_part.body.to_s).not_to include("/email/unsubscribe/")
        expect(message.text_part.body.to_s).not_to include("/email/unsubscribe/")
        expect(message.header["List-Unsubscribe"].to_s).to be_blank
        expect(message.header["List-Unsubscribe-Post"].to_s).to be_blank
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
