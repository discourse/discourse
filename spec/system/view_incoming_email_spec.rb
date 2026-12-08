# frozen_string_literal: true

RSpec.describe "Viewing incoming email" do
  fab!(:moderator)

  it "tabs through the sandboxed email and back into the dialog in both directions" do
    mail = Mail.new(content_type: "text/html", body: <<~HTML)
      <div style="height: 200vh">Message body</div>
      <a href="#first">First link</a>
      <a href="#last">Last link</a>
    HTML
    post = Fabricate(:post, via_email: true, raw_email: mail.encoded)
    sign_in(moderator)
    visit(post.url)
    find("button.via-email").click
    click_button(I18n.t("js.post.raw_email.displays.html_part.button"))

    frame = find("iframe.incoming-email-html-part")
    within_frame(frame) { expect(page).to have_link("First link") }
    find_link(I18n.t("js.raw_email.open_html")).send_keys(:tab)
    expect(page).to have_css("[role='tabpanel']:focus")
    page.send_keys(:tab)
    page.send_keys(:page_down)
    within_frame(frame) do
      try_until_success { expect(page.evaluate_script("window.scrollY")).to be_positive }
    end
    page.send_keys(:tab)
    within_frame(frame) { expect(page).to have_css("a:focus", text: "First link") }
    page.send_keys(:tab)
    within_frame(frame) { expect(page).to have_css("a:focus", text: "Last link") }
    page.send_keys(:tab)
    expect(page).to have_css(".modal-close:focus")

    page.send_keys(%i[shift tab])
    within_frame(frame) { expect(page).to have_css("a:focus", text: "Last link") }
    page.send_keys(%i[shift tab])
    within_frame(frame) { expect(page).to have_css("a:focus", text: "First link") }
    page.send_keys(%i[shift tab])
    within_frame(frame) { expect(page).to have_css("body:focus") }
    page.send_keys(%i[shift tab])
    expect(page).to have_css("[role='tabpanel']:focus")
  end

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
