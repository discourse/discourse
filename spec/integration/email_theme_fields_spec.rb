# frozen_string_literal: true

RSpec.describe "Email theme header and footer" do
  fab!(:theme) do
    Fabricate(:theme).tap do |theme|
      theme.set_field(
        target: :email,
        name: "header",
        value: "<div class='email-header'>%{header_branding}</div>",
      )
      theme.set_field(
        target: :email,
        name: "footer",
        value:
          "<div class='email-footer'>%{footer_text} <a href='%{unsubscribe_url}'>%{unsubscribe_link}</a></div>",
      )
      theme.set_field(target: :translations, name: :en, value: <<~YAML)
          en:
            header_branding: "ACME Corp"
            footer_text: "All rights reserved"
            unsubscribe_link: "Unsubscribe"
        YAML
      theme.set_field(target: :translations, name: :fr, value: <<~YAML)
          fr:
            footer_text: "Tous droits réservés"
            unsubscribe_link: "Se désinscrire"
        YAML
      theme.save!
    end
  end

  fab!(:user)

  before do
    SiteSetting.default_theme_id = theme.id
    SiteSetting.enable_email_theme_header_and_footer = true
  end

  it "delivers translated signup branding in both parts with a preferences link" do
    mail = UserNotifications.signup(user)
    Email::Sender.new(mail, :signup, user).send

    parts = [mail.html_part.decoded, mail.text_part.decoded]
    expect(parts).to all(
      include(
        "ACME Corp",
        "All rights reserved",
        "Unsubscribe",
        "#{Discourse.base_url}/my/preferences",
      ),
    )
    expect(mail.html_part.decoded).to include("activate-account")
    expect(mail.text_part.decoded).not_to include("<div class='email-header'>")
  end

  context "with notification email" do
    fab!(:response) { Fabricate(:basic_reply, topic: Fabricate(:post).topic) }
    fab!(:notification) { Fabricate(:replied_notification, user:, post: response) }

    it "uses the per-recipient topic unsubscribe key for %{unsubscribe_url}" do
      mail =
        UserNotifications.user_replied(
          user,
          post: response,
          notification_type: notification.notification_type,
          notification_data_hash: notification.data_hash,
        )
      renderer = Email::Renderer.new(mail)
      list_unsubscribe = mail.header["List-Unsubscribe"].value.match(/<([^>]+)>/)[1]

      expect(renderer.html).to include(list_unsubscribe, "/email/unsubscribe/")
      expect(renderer.text).to include(list_unsubscribe, "/email/unsubscribe/")
    end
  end

  context "with digest email" do
    fab!(:popular_topic) do
      Fabricate(:topic, user: Fabricate(:coding_horror), created_at: 1.hour.ago)
    end

    it "uses the digest unsubscribe key and recipient locale in both formats" do
      SiteSetting.allowed_user_locales = "all"
      user.update!(locale: "fr")
      renderer = Email::Renderer.new(UserNotifications.digest(user))
      parts = [renderer.html, renderer.text]

      expect(parts).to all(include("Tous droits réservés", "Se désinscrire"))
      expect(parts).to all(exclude("All rights reserved"))
      expect(parts).to all(match(%r{/email/unsubscribe/[a-f0-9]{64}}))
    end

    it "uses the preferences URL without creating an unsubscribe key when links are skipped" do
      SiteSetting.apply_custom_styles_to_digest = false
      rendered_contents = nil

      expect do
        renderer = Email::Renderer.new(UserNotifications.digest(user, skip_unsubscribe_links: true))
        rendered_contents = [renderer.html, renderer.text]
      end.not_to change { UnsubscribeKey.count }

      expect(rendered_contents).to all(
        include("All rights reserved", "#{Discourse.base_url}/my/preferences"),
      )
      expect(rendered_contents).to all(exclude("/email/unsubscribe/"))
    end
  end
end
