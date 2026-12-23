# frozen_string_literal: true
require "highline/import"

module SystemHelpers
  include RSpec::Core::Pending

  MACOS_KEYBOARD = /darwin/i.match?(RUBY_PLATFORM)
  private_constant :MACOS_KEYBOARD
  PLATFORM_KEY_MODIFIER = MACOS_KEYBOARD ? :meta : :control

  # Pass to `send_keys` to move the caret to the start of the current line in a
  # contenteditable. The Home key doesn't move the caret on macOS; Cmd+Left does.
  LINE_START_KEY = MACOS_KEYBOARD ? %i[meta left] : :home
  PAGE_TOP_KEY = MACOS_KEYBOARD ? %i[meta up] : :home
  PAGE_BOTTOM_KEY = MACOS_KEYBOARD ? %i[meta down] : :end

  def pause_test
    msg = "Test paused. Press enter to resume, or `d` + enter to start debugger.\n\n"
    targets =
      begin
        JSON.parse(
          Net::HTTP.get(
            CHROME_REMOTE_DEBUGGING_ADDRESS,
            "/json/list",
            CHROME_REMOTE_DEBUGGING_PORT,
          ),
        )
      rescue Errno::ECONNREFUSED
        []
      end
    msg += "Browser inspection URLs:\n" if targets.any?

    socat_pid = nil

    exposed_port = ENV["SELENIUM_FORWARD_DEVTOOLS_TO_PORT"].presence
    if exposed_port && targets.any?
      socat_pid =
        fork do
          exec "socat tcp-listen:#{exposed_port},reuseaddr,fork tcp:localhost:#{CHROME_REMOTE_DEBUGGING_PORT}"
        end
    end

    targets.each do |result|
      devtools_url = result["devtoolsFrontendUrl"]

      devtools_url.gsub!(":#{CHROME_REMOTE_DEBUGGING_PORT}", ":#{exposed_port}") if exposed_port

      if ENV["CODESPACE_NAME"]
        devtools_url =
          devtools_url
            .gsub(
              "localhost:#{exposed_port}",
              "#{ENV["CODESPACE_NAME"]}-#{exposed_port}.#{ENV["GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN"]}",
            )
            .gsub("http://", "https://")
            .gsub("ws=", "wss=")
      end

      msg += " - (#{result["type"]}) #{devtools_url} (#{URI(result["url"]).path})\n"
    end

    result = ask("\n\e[33m#{msg}\e[0m")
    debugger if result == "d" # rubocop:disable Lint/Debugger
    puts "\e[33mResuming...\e[0m"
    Process.kill("TERM", socat_pid) if socat_pid
    self
  end

  def sign_in(user)
    visit File.join(
            GlobalSetting.relative_url_root || "",
            "/session/#{user.encoded_username}/become.json?redirect=false",
          )

    status, body = JSON.parse(page.evaluate_script(<<~JS))
      JSON.stringify([
        performance.getEntriesByType("navigation")[0]?.responseStatus,
        document.body.innerText,
      ])
    JS

    expect(body).to eq("Signed in to #{user.username} successfully")
    expect(status).to eq(200)
  end

  def setup_system_test
    # `time:` freezes Ruby and the page's JavaScript clock, but not the browser's cookie-store
    # clock. Persistent cookies use an absolute expiry based on Ruby time, so historical examples
    # can create cookies the browser rejects as expired. The sign-in response still succeeds, but
    # subsequent requests are anonymous. Browser state is reset after each example, so system tests
    # only need session cookies.
    SiteSetting.persistent_sessions = false
    SiteSetting.login_required = false
    SiteSetting.has_login_hint = false
    SiteSetting.global_notice = ""
    SiteSetting.external_system_avatars_url = ""
    SiteSetting.enable_user_tips = false
    if ENV["S3_SYSTEM_TEST_ENDPOINT"].present?
      s3_host = URI(ENV.fetch("S3_SYSTEM_TEST_ENDPOINT")).host
      s3_bucket = ENV.fetch("S3_SYSTEM_TEST_BUCKET")
      SiteSetting.allowed_internal_hosts =
        (
          SiteSetting.allowed_internal_hosts.to_s.split("|") + [s3_host, "#{s3_bucket}.#{s3_host}"]
        ).join("|")
    end
  end

  # Waits until the browser has handled every MessageBus message published so
  # far, so a late re-render can't replace the UI the next action targets.
  def wait_for_message_bus_catch_up(timeout: Capybara.default_max_wait_time)
    behind = MessageBusTestSync.flush!(page, timeout:)
    expect(behind).to be_blank, "MessageBus client is still behind: #{behind.inspect}"
  end

  def try_until_success(timeout: Capybara.default_max_wait_time, frequency: 0.01, reason: nil)
    deadline ||= Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout.to_f
    backoff ||= frequency
    yield
  rescue RSpec::Expectations::ExpectationNotMetError,
         Capybara::ExpectationNotMet,
         Capybara::ElementNotFound
    remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
    raise if remaining <= 0

    sleep [backoff, remaining].min
    raise if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

    backoff += frequency
    retry
  end

  def wait_for_browser_condition(expression, *arguments)
    try_until_success do
      unless page.evaluate_script(expression, *arguments)
        raise Capybara::ExpectationNotMet, "Timed out waiting for #{expression}"
      end
    end
  end

  def wait_for_attribute(
    element,
    attribute,
    value,
    timeout: Capybara.default_max_wait_time,
    frequency: 0.01
  )
    try_until_success(timeout: timeout, frequency: frequency) do
      expect(element[attribute.to_sym]).to eq(value)
    end
  end

  # Waits for an element to stop animating up to timeout seconds,
  # then raises a Capybara error if it does not stop.
  #
  # This is based on getBoundingClientRect, where Y is the distance
  # from the top of the element to the top of the viewport, and X
  # is the distance from the leftmost edge of the element to the
  # left of the viewport. The viewpoint origin (0, 0) is at the
  # top left of the page.
  #
  # Once X and Y stop changing based on the current vs previous position,
  # then we know the animation has stopped and the element is stabilised,
  # at which point we can click on it without fear of Capybara mis-clicking.
  #
  # c.f. https://developer.mozilla.org/en-US/docs/Web/API/Element/getBoundingClientRect
  def wait_for_animation(element, timeout: Capybara.default_max_wait_time)
    old_element_x = nil
    old_element_y = nil

    try_until_success(timeout: timeout) do
      current_element_x = element.rect[:x]
      current_element_y = element.rect[:y]

      stopped_moving = current_element_x == old_element_x && current_element_y == old_element_y

      old_element_x = current_element_x
      old_element_y = current_element_y

      raise Capybara::ExpectationNotMet if !stopped_moving
    end
  end

  def resize_window(width: nil, height: nil)
    original_size = Capybara.current_session.current_window.size
    Capybara.current_session.current_window.resize_to(
      width || original_size[0],
      height || original_size[1],
    )
    yield
  ensure
    Capybara.current_session.current_window.resize_to(original_size[0], original_size[1])
  end

  def using_browser_timezone(timezone, &example)
    using_session(timezone) do
      page.driver.with_browser_page do |browser_page|
        browser_page.override_timezone(timezone)
        freeze_time(&example)
      end
    end
  end

  def select_all_content(selector)
    js = <<-JS
      const el = document.querySelector(arguments[0]);
      const selection = window.getSelection();
      const range = document.createRange();
      range.selectNodeContents(el);
      selection.removeAllRanges();
      selection.addRange(range);
    JS

    page.execute_script(js, selector)
  end

  def select_text_range(selector, start = 0, offset = 5)
    expect(page).to have_selector(selector)

    js = <<-JS
      const node = document.querySelector(arguments[0]).childNodes[0];
      const selection = window.getSelection();
      const range = document.createRange();
      range.selectNodeContents(node);
      range.setStart(node, arguments[1]);
      range.setEnd(node, arguments[1] + arguments[2]);
      selection.removeAllRanges();
      selection.addRange(range);
    JS

    page.execute_script(js, selector, start, offset)
  end

  def current_active_element
    {
      classes: page.evaluate_script("document.activeElement.className"),
      id: page.evaluate_script("document.activeElement.id"),
    }
  end

  def fake_scroll_down_long(selector_to_make_tall = "#main-outlet")
    find(selector_to_make_tall)
    execute_script(<<~JS)
      (function() {
        const el = document.querySelector("#{selector_to_make_tall}");
        if (!el) {
          throw new Error("Element '#{selector_to_make_tall}' not found");
        }
        el.style.minHeight = "10000px";

        const sentinel = document.createElement("div");
        sentinel.id = "scroll-sentinel";
        sentinel.style.width = "1px";
        sentinel.style.height = "1px";
        document.body.appendChild(sentinel);
      })();
    JS
    find("#scroll-sentinel")
    execute_script('document.getElementById("scroll-sentinel").scrollIntoView()')
  end

  def setup_or_skip_s3_system_test(enable_secure_uploads: false, enable_direct_s3_uploads: true)
    skip_unless_s3_system_specs_enabled!

    SiteSetting.enable_s3_uploads = true

    SiteSetting.s3_upload_bucket = ENV.fetch("S3_SYSTEM_TEST_BUCKET")
    SiteSetting.enable_upload_debug_mode = true

    SiteSetting.s3_access_key_id = ENV.fetch("S3_SYSTEM_TEST_ACCESS_KEY_ID")
    SiteSetting.s3_secret_access_key = ENV.fetch("S3_SYSTEM_TEST_SECRET_ACCESS_KEY")
    SiteSetting.s3_endpoint = ENV.fetch("S3_SYSTEM_TEST_ENDPOINT")

    SiteSetting.enable_direct_s3_uploads = enable_direct_s3_uploads
    SiteSetting.secure_uploads = enable_secure_uploads

    s3_options = S3Helper.s3_options(SiteSetting)
    Aws::S3::Client.new(**s3_options, force_path_style: true).put_bucket_policy(
      bucket: SiteSetting.s3_upload_bucket,
      policy: {
        Version: "2012-10-17",
        Statement: [
          {
            Effect: "Allow",
            Principal: "*",
            Action: "s3:GetObject",
            Resource: "arn:aws:s3:::#{SiteSetting.s3_upload_bucket}/*",
          },
        ],
      }.to_json,
    )
  end

  def skip_unless_s3_system_specs_enabled!
    if ENV["S3_SYSTEM_TEST_ENDPOINT"].blank?
      skip("S3 system specs require S3_SYSTEM_TEST_ENDPOINT and its related credentials.")
    end
  end

  def skip_on_ci!(message = "Flaky on CI")
    skip(message) if ENV["CI"]
  end

  def click_logo
    PageObjects::Components::Logo.new.click
  end

  def is_mobile?
    !!RSpec.current_example.metadata[:mobile]
  end

  def with_logs
    browser_logger = nil
    page.driver.with_browser_page do |browser_page|
      browser_logger = SystemBrowserLogger.new(browser_page)
    end

    yield(browser_logger)
  end

  # This method can be used to run a system test with a user that has a physical security key by adding a virtual
  # authenticator to the browser. It will automatically remove the virtual authenticator after the block is executed.
  #
  # Example:
  #  with_security_key(user, options) do
  #    <your system test code here>
  #  end
  #
  def with_security_key(user)
    # The public and private keys are complicated to generate programmatically, so we generate it by running the
    # `spec/user_preferences/security_keys_spec.rb` test and uncommenting the lines that print the keys.
    public_key_base64 =
      "pQECAyYgASFYIJhY+jDNJM8g0lyKP3ivDxs+mrKXqfKUY3f7Uo4pWTPDIlggj03xktSm0JTSqbDefhu5WAKH7VRQmWXotjtI/8ka/P0="
    private_key_base64 =
      "MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQg2AWg10o6aoM0s55halZvcQLnpM2tVO2D8Ugw7wFCjzyhRANCAASYWPowzSTPINJcij94rw8bPpqyl6nylGN3-1KOKVkzw49N8ZLUptCU0qmw3n4buVgCh-1UUJll6LY7SP_JGvz9"
    credential_id_base64 = Base64.strict_encode64(SecureRandom.random_bytes(32))
    credential_id_bytes = Base64.urlsafe_decode64(credential_id_base64)
    private_key_bytes = Base64.urlsafe_decode64(private_key_base64)

    with_virtual_authenticator do |cdp_client, authenticator_id|
      cdp_client.send_message(
        "WebAuthn.addCredential",
        params: {
          authenticatorId: authenticator_id,
          credential: {
            credentialId: Base64.strict_encode64(credential_id_bytes),
            isResidentCredential: false,
            rpId: DiscourseWebauthn.rp_id,
            privateKey: Base64.strict_encode64(private_key_bytes),
            signCount: 1,
          },
        },
      )

      Fabricate(
        :user_security_key,
        user:,
        public_key: public_key_base64,
        credential_id: credential_id_base64,
        name: "First Key",
      )

      yield
    end
  end

  def with_virtual_authenticator(options = {})
    page.driver.with_browser_page do |browser_page|
      cdp_client = browser_page.context.new_cdp_session(browser_page)
      cdp_client.send_message("WebAuthn.enable")

      authenticator_options = {
        protocol: "ctap2",
        transport: "usb",
        hasResidentKey: false,
        hasUserVerification: false,
        automaticPresenceSimulation: true,
      }.merge(options)

      response =
        cdp_client.send_message(
          "WebAuthn.addVirtualAuthenticator",
          params: {
            options: authenticator_options,
          },
        )

      authenticator_id = response["authenticatorId"]

      begin
        yield(cdp_client, authenticator_id)
      ensure
        cdp_client.send_message(
          "WebAuthn.removeVirtualAuthenticator",
          params: {
            authenticatorId: authenticator_id,
          },
        )

        cdp_client.send_message("WebAuthn.disable")
      end
    end
  end

  def add_cookie(options = {})
    page.driver.with_browser_page do |browser_page|
      browser_page.context.add_cookies(
        [{ domain: Discourse.current_hostname, path: "/" }.merge(options)],
      )
    end
  end

  def expect_no_alert
    opened_dialog = false

    page.driver.with_browser_page do |browser_page|
      browser_page.on("dialog", ->(dialog) { opened_dialog = true })

      yield

      expect(opened_dialog).to eq(false)
    end
  end

  def get_rgb_color(element, property = "backgroundColor")
    css_property = property.underscore.dasherize

    try_until_success do
      style_hash = element.style(css_property)
      color = style_hash[css_property]
      raise Capybara::ExpectationNotMet if color.blank?
      color
    end
  end

  # should be used only on very rare occasion when you need to wait for something
  # that is not visually changing on the page
  def wait_for_timeout(ms = 100)
    page.driver.with_browser_page { |browser_page| browser_page.wait_for_timeout(ms) }
  end

  def wait_until_hidden(element)
    element.native.wait_for_element_state("hidden")
  rescue MiniCapybaraDriver::BrowserError => e
    raise unless detached_element_error?(e)
  end

  # Retries the block on "Element is not attached to the DOM" error.
  # That's usually a `find(...).click` racing a re-render.
  def with_dom_retry(timeout: Capybara.default_max_wait_time)
    deadline = Time.current + timeout.seconds
    begin
      yield
    rescue MiniCapybaraDriver::BrowserError => e
      retry if detached_element_error?(e) && Time.current < deadline
      raise
    end
  end

  def detached_element_error?(error)
    error.is_a?(MiniCapybaraDriver::BrowserError) &&
      error.message.include?("Element is not attached to the DOM")
  end

  def locator(selector, locator = nil)
    if locator
      locator.locator(selector)
    else
      page.driver.with_browser_page { |browser_page| browser_page.locator(selector) }
    end
  end

  def tap_screen_at(x, y)
    page.driver.with_browser_page { |browser_page| browser_page.touchscreen.tap_point(x, y) }
  end

  def html_translation_to_text(html_translation)
    Nokogiri.HTML5(html_translation).at("body").inner_text
  end

  def capture_log_entries(controller:, entries:, action: nil)
    log = Rails.root.join("log", "#{Rails.env}.log")
    File.truncate(log, 0) if File.exist?(log)

    yield

    read =
      lambda do
        return [] unless File.exist?(log)
        File.open(log) do |f|
          f
            .read
            .lines
            .reject { |l| l.strip.empty? }
            .filter_map do |line|
              JSON.parse(line)
            rescue JSON::ParserError
              nil
            end
            .select { |e| e["controller"] == controller && (action.nil? || e["action"] == action) }
        end
      end

    try_until_success { raise Capybara::ExpectationNotMet if read.call.size < entries }
    read.call
  end
end
