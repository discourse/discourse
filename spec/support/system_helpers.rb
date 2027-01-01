# frozen_string_literal: true
require "base64"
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
    path =
      File.join(
        GlobalSetting.relative_url_root || "",
        "/session/#{user.encoded_username}/become.json?redirect=false",
      )

    if WarmSystemRuntime.enabled?
      warm_result =
        if WarmSystemRuntime.parked?(page)
          WarmSystemRuntime.try_warm_sign_in(page, path)
        else
          WarmSystemRuntime.try_soft_sign_in(page, path)
        end

      if warm_result
        status, body = warm_result
        expect(body).to eq("Signed in to #{user.username} successfully")
        expect(status).to eq(200)
        return
      end
    end

    visit path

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

    # Runs system specs with the site and the spec process in another language,
    # e.g. `SYSTEM_SPEC_LOCALE=de bin/rspec spec/system`. Specs that use
    # `I18n.t` for interface texts then expect the translated text. Examples
    # tagged `english_only` check English wording or formats and stay in English.
    # Seeded categories, topics and automatic groups get their names in that
    # language, like on a site that was set up in it.
    if (locale = ENV["SYSTEM_SPEC_LOCALE"]).present? &&
         !RSpec.current_example&.metadata&.[](:english_only)
      SiteSetting.default_locale = locale
      I18n.locale = locale
      SeedData::Categories.with_default_locale.update
      # A site set up in that language has no redirect from the English slug.
      Permalink.where(category_id: SiteSetting.uncategorized_category_id).delete_all
      SeedData::Topics.with_default_locale.update
      localize_automatic_group_names
    end

    if ENV["S3_SYSTEM_TEST_ENDPOINT"].present?
      s3_host = URI(ENV.fetch("S3_SYSTEM_TEST_ENDPOINT")).host
      s3_bucket = ENV.fetch("S3_SYSTEM_TEST_BUCKET")
      GlobalSetting.stubs(:allowed_internal_hosts).returns("#{s3_host}|#{s3_bucket}.#{s3_host}")
    end
  end

  # Only the names, like `Group.refresh_automatic_group!` sets them: refreshing
  # would also change who is in the trust level groups.
  def localize_automatic_group_names
    Group
      .where(id: Group::AUTO_GROUPS.values)
      .each do |group|
        key = Group::AUTO_GROUPS.key(group.id)
        name = I18n.t("groups.default_names.#{key}")
        group.name = name if Group.can_use_name?(name, group)
        group.full_name = I18n.t("groups.default_full_names.#{key}")
        group.save!(validate: false) if group.changed?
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
      const done = arguments[arguments.length - 1];
      const el = document.querySelector(arguments[0]);
      const selection = window.getSelection();
      const range = document.createRange();
      range.selectNodeContents(el);
      document.addEventListener("selectionchange", () => done(), { once: true });
      selection.removeAllRanges();
      selection.addRange(range);
    JS

    page.evaluate_async_script(js, selector)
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

  # Drives a real native drag through CDP drag interception.
  #
  # Capybara's own `drag_to` synthesises mouse events, and a native drag driven
  # that way can fire `dragstart` and then stall with no `dragover`, `drop` or
  # `dragend`, so the drop silently no-ops.
  #
  # `source:` and `target:` are CSS selectors.
  #
  # `source_position:` picks the press point, which decides what starts: a press
  # on a text input starts a text-selection drag that stalls the same way, and a
  # drag handle only starts a drag when the press lands inside it.
  #
  # `target_position:` (`{ x:, y: }` from the target's top-left) picks where the
  # drop lands; the centre is the ambiguous midpoint of a before/after zone.
  # `steps:` adds intermediate moves for a drag that needs more to register.
  #
  # This does NOT wait for the client to settle: that wait lives in Capybara's
  # Capybara node methods. Direct browser calls bypass it. Assert
  # through a retrying matcher, not a value read once.
  def drag_and_drop(source:, target:, source_position: nil, target_position: nil, steps: nil)
    page.driver.with_browser_page do |browser_page|
      options = {}
      options[:sourcePosition] = source_position if source_position
      options[:targetPosition] = target_position if target_position
      options[:steps] = steps if steps
      browser_page.drag_and_drop(source, target, **options)
    end
  end

  # Simulates dragging local files onto a CSS target. The block runs while hovering.
  # Pass drop: false to leave the target without uploading.
  def drag_and_drop_from_filesystem(files:, target:, drop: true)
    element = find(target)
    file_payloads =
      Array(files).map do |path|
        name = File.basename(path)
        {
          name:,
          type: MiniMime.lookup_by_filename(name)&.content_type || "application/octet-stream",
          content: Base64.strict_encode64(File.binread(path)),
        }
      end

    dispatch = lambda { |*events| page.execute_script(<<~JS, element, file_payloads, events) }
        const [element, files, events] = arguments;
        const dataTransfer = new DataTransfer();
        for (const { name, type, content } of files) {
          const bytes = Uint8Array.from(atob(content), (character) => character.charCodeAt(0));
          dataTransfer.items.add(new File([bytes], name, { type }));
        }

        for (const event of events) {
          element.dispatchEvent(new DragEvent(event, { dataTransfer, bubbles: true, cancelable: true }));
        }
      JS

    dispatch.call("dragenter", "dragover")
    yield if block_given?
    dispatch.call(drop ? "drop" : "dragleave")
  end

  # A native drag that pauses over an intermediate element before dropping, for
  # a destination that only appears once a drag has dwelt somewhere.
  #
  # `drag_and_drop` cannot express this. The driver drag is one atomic
  # call, so there is no point during it at which to wait.
  #
  # The drag is driven by hand instead. That needs CDP drag interception, or
  # Chromium treats the press as an OS drag and stops reporting the moves after.
  #
  # `over:` is the element to dwell on, `to:` the one to drop on. The block runs
  # while the drag is still open, which is where to wait for what it reveals.
  #
  # Like `drag_and_drop`, this bypasses Capybara's client-settle wait, so assert
  # through a retrying matcher rather than a value read once.
  def drag_and_hold(from:, over:, to:, steps: 10)
    page.driver.with_browser_page do |browser_page|
      session = browser_page.context.new_cdp_session(browser_page)
      session.send_message("Input.setInterceptDrags", params: { "enabled" => true })

      start_x, start_y = viewport_centre_of(browser_page, from)
      over_x, over_y = viewport_centre_of(browser_page, over)

      browser_page.mouse.move(start_x, start_y)
      browser_page.mouse.down
      # Stepped, so the drag is seen crossing the threshold rather than
      # teleporting past it, and so the dwell sees more than one move.
      browser_page.mouse.move(over_x, over_y, steps: steps)
    end

    begin
      # Outside the driver block, so Capybara's own matchers work normally in it.
      yield if block_given?
      page.driver.with_browser_page do |browser_page|
        drop_x, drop_y = viewport_centre_of(browser_page, to)
        browser_page.mouse.move(drop_x, drop_y, steps: steps)
      end
    ensure
      # Released even when an in-drag assertion fails, so the example does not
      # run its remaining hooks with the button still held.
      page.driver.with_browser_page { |browser_page| browser_page.mouse.up }
    end
  end

  # Waited for rather than queried once. `query_selector` returns nil without
  # waiting, so a missing element fails as a NoMethodError naming nothing useful.
  def viewport_centre_of(browser_page, selector)
    node =
      browser_page.wait_for_selector(
        selector,
        state: "visible",
        timeout: Capybara.default_max_wait_time * 1000,
      )
    node.scroll_into_view_if_needed
    box = node.bounding_box
    [box["x"] + box["width"] / 2, box["y"] + box["height"] / 2]
  end

  # Drives a press-drag-release with the real mouse, for the surfaces built on
  # pointer events rather than native drag-and-drop.
  #
  # Not interchangeable with `drag_and_drop`: CDP drag interception suppresses
  # the ordinary mouse moves a pointer gesture needs, so a pointer-driven
  # surface sees the press and then nothing, exactly like a dead drag.
  #
  # `from:` is a CSS selector for the element to press. `to:` is an absolute
  # viewport point; `by:` is an offset from the press point, for when the distance
  # matters more than the destination. Movement is broken into `steps:` so a
  # gesture with a movement threshold actually crosses it, and so anything driven
  # by intermediate moves sees more than one.
  #
  # Like `drag_and_drop`, this bypasses Capybara's client-settle wait, so assert
  # through a retrying matcher rather than a value read once.
  #
  # The mouse moves through absolute viewport coordinates. An element below the
  # fold would otherwise be measured where it cannot be pressed, so it is scrolled
  # into view first and measured after.
  #
  # Pass a block to assert on the page while the gesture is still open: it runs
  # after the pointer has moved and before the release, so anything a drag holds
  # for its own duration is still there to be seen. Without one, asserting only
  # that such a mark is absent afterwards would pass just as well against a drag
  # that never started.
  def drag_with_pointer(from:, to: nil, by: nil, steps: 10)
    raise ArgumentError, "pass exactly one of to: or by:" if to.nil? == by.nil?

    page.driver.with_browser_page do |browser_page|
      # Waited for rather than queried once: `query_selector` returns nil without
      # waiting, so a not-yet-rendered element would fail as a `NoMethodError` on
      # nil, naming neither the selector nor the timing.
      # Capybara's configured wait time: the driver is registered
      # without `default_timeout`, so a missing handle would otherwise stall the
      # example for half a minute before failing.
      node =
        browser_page.wait_for_selector(
          from,
          state: "visible",
          timeout: Capybara.default_max_wait_time * 1000,
        )
      node.scroll_into_view_if_needed
      box = node.bounding_box
      start_x = box["x"] + box["width"] / 2
      start_y = box["y"] + box["height"] / 2
      end_x = to ? to[:x] : start_x + by.fetch(:x, 0)
      end_y = to ? to[:y] : start_y + by.fetch(:y, 0)

      browser_page.mouse.move(start_x, start_y)
      browser_page.mouse.down
      # Stepped rather than a single jump: a gesture with a threshold needs to be
      # seen crossing it, not teleported past it.
      browser_page.mouse.move(end_x, end_y, steps: steps)
    end

    begin
      # Outside the driver block, so Capybara's own matchers work normally in it.
      yield if block_given?
    ensure
      # Released even when an in-gesture assertion fails, so the example does not
      # run its remaining hooks with the button still held.
      page.driver.with_browser_page { |browser_page| browser_page.mouse.up }
    end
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
