# frozen_string_literal: true

RSpec.describe RejectionMailer do
  fab!(:user)

  describe "send_rejection" do
    context "when sending rejection email" do
      let(:template_args) do
        { former_title: "Mail Subject", destination: user.email, site_name: SiteSetting.title }
      end
      let(:reject_mail) do
        RejectionMailer.send_rejection("email_reject_topic_not_found", user.email, template_args)
      end

      it "renders the senders email" do
        expect(reject_mail.to).to eql([user.email])
      end

      it "renders the subject" do
        expect(reject_mail.subject).to be_present
      end

      it "renders site title in subject" do
        expect(reject_mail.subject).to match(SiteSetting.title)
      end

      it "renders the body" do
        expect(reject_mail.body).to be_present
      end
    end

    context "when sender-written arguments contain markup" do
      let(:base_args) { { site_name: SiteSetting.title } }

      def render_html(template, template_args)
        Email::Renderer.new(
          RejectionMailer.send_rejection(template, user.email, template_args),
        ).html
      end

      it "renders former_title and destination as literal text while preserving template markup" do
        SiteSetting.watched_words_regular_expressions = true
        Fabricate(
          :watched_word,
          word: "[0a-z]{20,}",
          action: WatchedWord.actions[:replace],
          replacement: ":warning:",
        )
        Fabricate(
          :watched_word,
          word: "watchlink",
          action: WatchedWord.actions[:link],
          replacement: "https://evil.example/ww",
        )
        WordWatcher.clear_cache!

        mail =
          RejectionMailer.send_rejection(
            "email_reject_bad_destination_address",
            user.email,
            base_args.merge(
              former_title:
                "# Alert\r\n&#10;**bold** [Sign in](https://evil.example/login) ![x](https://evil.example/p.png) @system :smile: watchlink <!--",
              destination: [
                '"Team  A"@forum.example',
                '"[Sign in](https://evil.example/to)"@forum.example',
              ],
            ),
          )
        doc = Nokogiri::HTML5.parse(Email::Renderer.new(mail).html)

        expect(doc.css("h1, strong, img, .mention, .emoji")).to be_empty
        expect(doc.css("a").map { |link| link["href"] }).to contain_exactly(
          "#{Discourse.base_url}/about",
        )
        expect(doc.text).to include(
          "Here are some things to check",
          "# Alert &#10;**bold**",
          '"Team  A"@forum.example, "[Sign in](https://evil.example/to)"@forum.example',
        )
        expect(mail.text_part.body.to_s).not_to include('["')
      end

      it "renders multiline rejected_errors literally with line breaks" do
        html =
          render_html(
            "email_reject_attachment",
            base_args.merge(
              former_title: "A topic",
              destination: "forum@forum.example",
              rejected_errors: "[Sign in](https://evil.example/f).txt: bad\n<b>two.exe</b>: bad",
            ),
          )
        doc = Nokogiri::HTML5.parse(html)

        expect(doc.css("b")).to be_empty
        expect(doc.css("a").map { |link| link["href"] }).to contain_exactly(
          "#{Discourse.base_url}/about",
        )
        expect(html).to include(
          "[Sign in](https://evil.example/f).txt: bad<br>&lt;b&gt;two.exe&lt;/b&gt;: bad",
        )
      end

      it "keeps trusted short_url links active and fails closed for unknown arguments" do
        short_url = "#{Discourse.base_url}/p/42"
        old_doc =
          Nokogiri::HTML5.parse(
            render_html(
              "email_reject_old_destination",
              base_args.merge(
                former_title: "Old",
                destination: "reply@forum.example",
                short_url: short_url,
                number_of_days: 30,
              ),
            ),
          )
        expect(old_doc.css("a").map { |link| link["href"] }).to include(short_url)

        I18n.backend.store_translations(
          :en,
          system_messages: {
            email_reject_custom: {
              subject_template: "Custom",
              text_body_template: "Extra: %{custom_untrusted}",
            },
          },
        )
        custom_doc =
          Nokogiri::HTML5.parse(
            render_html(
              "email_reject_custom",
              base_args.merge(custom_untrusted: "[Click](https://evil.example/c)"),
            ),
          )
        expect(custom_doc.css("a")).to be_empty
        expect(custom_doc.text).to include("[Click](https://evil.example/c)")
      ensure
        I18n.backend.reload!
      end
    end

    it "raises when literal_template_args is passed as a symbol or string" do
      [
        { former_title: "A topic", literal_template_args: [] },
        { "former_title" => "A topic", "literal_template_args" => [] },
      ].each do |args|
        expect {
          RejectionMailer.send_rejection("email_reject_topic_not_found", user.email, args).message
        }.to raise_error(ArgumentError, "Reserved key in template arguments")
      end
    end
  end
end
