# frozen_string_literal: true

RSpec.describe "Viewing incoming email" do
  fab!(:moderator)

  it "renders attached images without requesting remote images in either HTML view" do
    mail = Mail.new
    mail.attachments.inline["logo.png"] = {
      content: file_from_fixtures("logo.png", "images").read,
      content_id: "logo@example.test",
      mime_type: "image/png",
    }
    mail.html_part = Mail::Part.new(content_type: "text/html", body: <<~HTML)
      <img alt="Embedded logo" src="cid:logo@example.test">
      <img alt="" width="1" height="1" src="https://images.example.test/pixel.png">
    HTML
    post = Fabricate(:post, via_email: true, raw_email: mail.encoded)
    requests = []
    page.driver.with_playwright_page do |browser_page|
      browser_page.context.route(
        "https://images.example.test/**",
        ->(route, request) do
          requests << request.url
          route.abort
        end,
      )
    end

    sign_in(moderator)
    visit(post.url)
    find("button.via-email").click
    click_button(I18n.t("js.post.raw_email.displays.html_part.button"))

    within_frame(find("iframe.incoming-email-html-part")) { expect_embedded_logo }
    preview = window_opened_by { click_link(I18n.t("js.raw_email.open_html")) }
    within_window(preview) { expect_embedded_logo }
    expect(requests).to be_empty
  end

  def expect_embedded_logo
    logo = find("img[alt='Embedded logo']")
    expect(logo.evaluate_script("this.decode().then(() => this.naturalWidth)")).to be_positive
  end
end
