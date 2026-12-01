# frozen_string_literal: true

# Playwright/Chrome driver setup for system specs: the remote-debugging endpoint,
# the Chrome launch args, and driver registration.
CHROME_REMOTE_DEBUGGING_PORT =
  ((ENV["CHROME_REMOTE_DEBUGGING_PORT"] || 50_062).to_i + ENV["TEST_ENV_NUMBER"].to_i).to_s
CHROME_REMOTE_DEBUGGING_ADDRESS = ENV["CHROME_REMOTE_DEBUGGING_ADDRESS"] || "127.0.0.1"

module SystemDrivers
  # On Rails 7, we have seen instances of deadlocks between the lock in [ActiveRecord::ConnectionAdapters::AbstractAdapter](https://github.com/rails/rails/blob/9d1673853f13cd6f756315ac333b20d512db4d58/activerecord/lib/active_record/connection_adapters/abstract_adapter.rb#L86)
  # and the lock in [ActiveRecord::ModelSchema](https://github.com/rails/rails/blob/9d1673853f13cd6f756315ac333b20d512db4d58/activerecord/lib/active_record/model_schema.rb#L550).
  # To work around this problem, we are going to preload all the model schemas before running any system tests so that
  # the lock in ActiveRecord::ModelSchema is not acquired at runtime. This is a temporary workaround while we report
  # the issue to the Rails.
  def self.preload_model_schemas!
    return if @schemas_preloaded

    ActiveRecord::Base.connection.data_sources.each do |table|
      ActiveRecord::Base.connection.schema_cache.add(table)
    end

    @schemas_preloaded = true
  end

  UNTHROTTLED_FRAMES_ARG = "--disable-frame-rate-limit"

  MOBILE_USER_AGENT =
    "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1"

  def self.allow_network_hosts(example)
    Array(example.metadata[:allow_network]).map(&:to_s).map(&:strip).reject(&:empty?).uniq.sort
  end

  # Include the browser mode in the key so a recorded or headed example can't
  # reuse the faster, persistent headless context from a previous example.
  def self.driver_for(example)
    driver = [:playwright]
    driver << :mobile if example.metadata[:mobile]
    driver << (use_headless_shell?(example) ? :headless_shell : :chrome)

    hosts = allow_network_hosts(example)
    driver << "net#{Digest::SHA1.hexdigest(hosts.join(","))[0, 10]}" if hosts.any?

    driver.join("_").to_sym
  end

  def self.headless?
    (ENV["PLAYWRIGHT_HEADLESS"].presence || ENV["SELENIUM_HEADLESS"].presence) != "0"
  end

  def self.use_headless_shell?(example)
    ENV["DISCOURSE_SYSTEM_TEST_HEADLESS_SHELL"] == "1" && headless? &&
      ENV["CAPYBARA_REMOTE_DRIVER_URL"].blank? && ENV["CAPYBARA_PLAYWRIGHT_SOFT_RESET"] != "0" &&
      ENV["PLAYWRIGHT_DEVTOOLS"] != "1" && ENV["SELENIUM_DEVTOOLS"] != "1" &&
      ENV["CHROME_LOAD_EXTENSIONS_MANIFEST"].blank? && !example.metadata[:video] &&
      !example.metadata[:trace]
  end

  def self.register!(example)
    use_shell = use_headless_shell?(example)
    base_options = {
      browser_type: :chromium,
      channel: use_shell ? :"chromium-headless-shell" : :chromium,
      headless: headless?,
      acceptDownloads: true,
      downloadsPath: Downloads::FOLDER,
      slowMo: ENV["PLAYWRIGHT_SLOW_MO_MS"].to_i, # https://playwright.dev/docs/api/class-browsertype#browser-type-launch-option-slow-mo
      playwright_cli_executable_path:
        ENV["PLAYWRIGHT_CLI_EXECUTABLE_PATH"].presence || "./node_modules/.bin/playwright",
      logger: Logger.new(IO::NULL),
      # NOTE: timezoneId is NOT set here because the driver is cached and reused,
      # so only the first test's timezone would be applied. Instead, we use CDP
      # to override the timezone per-test in the system before(:each) hook.
      colorScheme: example.metadata[:color_scheme],
    }

    if ENV["CAPYBARA_REMOTE_DRIVER_URL"].present?
      base_options[:browser] = :remote
      base_options[:url] = ENV["CAPYBARA_REMOTE_DRIVER_URL"]
    end

    chrome_args = {
      use_script_cache: use_shell,
      unthrottled_frames: use_shell && ENV["DISCOURSE_SYSTEM_TEST_UNTHROTTLED_FRAMES"] == "1",
    }
    register_chrome(
      use_shell ? :playwright_mobile_headless_shell : :playwright_mobile_chrome,
      **base_options,
      args: apply_base_chrome_args(**chrome_args),
      mobile: true,
    )
    desktop_driver = use_shell ? :playwright_headless_shell : :playwright_chrome
    register_chrome(
      desktop_driver,
      **base_options,
      args: apply_base_chrome_args(**chrome_args),
      mobile: false,
    )

    # Host resolver rules apply to the entire browser, so opted-in hosts need their own driver.
    hosts = allow_network_hosts(example)
    if hosts.any?
      register_chrome(
        driver_for(example),
        **base_options,
        args: apply_base_chrome_args(allow_network: hosts, **chrome_args),
        mobile: !!example.metadata[:mobile],
      )
    end

    Capybara.default_driver = desktop_driver
  end

  def self.register_chrome(name, mobile:, **options)
    mobile_options =
      if mobile
        {
          deviceScaleFactor: 3,
          isMobile: true,
          hasTouch: true,
          userAgent: MOBILE_USER_AGENT,
          defaultBrowserType: "webkit",
          viewport: ENV["PLAYWRIGHT_NO_VIEWPORT"] == "1" ? nil : { width: 390, height: 664 },
        }
      else
        viewport = ENV["PLAYWRIGHT_NO_VIEWPORT"] == "1" ? nil : { width: 1400, height: 1400 }
        { viewport: viewport, **hidpi_options(viewport) }
      end

    Capybara.register_driver(name) do |app|
      Capybara::Playwright::Driver.new(app, **options, **mobile_options)
    end
  end

  # Set CHROME_DEVICE_SCALE_FACTOR=2 to capture screenshots and video at twice
  # the viewport's resolution, for a screenshot someone will look at closely.
  def self.device_scale_factor
    factor = ENV["CHROME_DEVICE_SCALE_FACTOR"].to_i
    factor > 1 ? factor : 1
  end

  # Chromium composes video frames at the recording size, not the viewport, so
  # the recording has to be scaled too or the extra pixels are thrown away.
  def self.hidpi_options(viewport)
    return {} if device_scale_factor == 1

    options = { deviceScaleFactor: device_scale_factor }
    return options if viewport.nil?

    options.merge(
      record_video_size: {
        width: viewport[:width] * device_scale_factor,
        height: viewport[:height] * device_scale_factor,
      },
    )
  end

  def self.apply_base_chrome_args(
    args = [],
    allow_network: [],
    use_script_cache: false,
    unthrottled_frames: false
  )
    # A custom --disable-features replaces the generated list. Keep the browser
    # safeguards relevant to Chromium in our Linux test image alongside our flags.
    disabled_features = [
      # Avoid Google AI Mode eligibility requests during browser startup.
      "AimEnabled",
      # Avoid headed about:blank navigation hangs.
      # https://github.com/microsoft/playwright/issues/14047
      "AvoidUnnecessaryBeforeUnloadCheckSync",
      # Keep the profile alive when examples close and replace the last browser window.
      "DestroyProfileOnBrowserClose",
      # Keep HTTP test URLs on HTTP instead of attempting automatic HTTPS upgrades.
      "HttpsUpgrades",
      # Avoid casting device discovery and its local network traffic in the test container.
      "MediaRouter",
      # Avoid startup requests to Google network time servers.
      "NetworkTimeServiceQuerying",
      # Avoid downloading remote navigation optimization hints during startup.
      "OptimizationHints",
      # Avoid lost iframe clicks and file chooser events while painting is deferred.
      # https://github.com/microsoft/playwright/issues/28023
      "PaintHolding",
      # Preserve browser context storage state when an origin is loaded in an iframe.
      # https://github.com/microsoft/playwright/issues/32230
      "ThirdPartyStoragePartitioning",
      # Prevent browser translation prompts from interrupting tests in other locales.
      "Translate",
      # Avoid creating the internal address bar popup page when tests replace pages.
      "WebUIOmniboxPopup",
      # Avoid creating the companion AI Mode popup page when tests replace pages.
      "WebUIOmniboxAimPopup",
    ]

    # Chromium only consumes its compiled module cache without streaming compilation.
    disabled_features << "ScriptStreaming" if use_script_cache

    base_args = %W[
      --disable-search-engine-choice-screen
      --disable-features=#{disabled_features.join(",")}
      --no-sandbox
      --disable-dev-shm-usage
      --mute-audio
      --remote-allow-origins=*
      --disable-smooth-scrolling
      --js-flags=--no-enable-lazy-source-positions
    ]

    if unthrottled_frames
      # Avoid waiting for display refresh ticks in local headless interaction tests.
      base_args.push("--disable-gpu-vsync", UNTHROTTLED_FRAMES_ARG)
    end

    if ENV["PLAYWRIGHT_DEVTOOLS"].presence == "1" || ENV["SELENIUM_DEVTOOLS"].presence == "1"
      base_args << "--auto-open-devtools-for-tabs"
    end

    if !ENV["CI"]
      base_args << "--remote-debugging-port=" + CHROME_REMOTE_DEBUGGING_PORT
      base_args << "--remote-debugging-address=" + CHROME_REMOTE_DEBUGGING_ADDRESS
    end

    resolver_rules = ["MAP test.localhost:80 127.0.0.1:#{Capybara.server_port}"]
    if ENV["CI"]
      # Bypass the OS resolver for localhost lookups inside the browser.
      resolver_rules.push("MAP localhost [::1]", "MAP *.localhost [::1]")
    end

    # Block external network access from the browser by resolving any host that
    # isn't explicitly excluded to NXDOMAIN. System specs should never reach out
    # to the real internet; this fails fast instead of hanging or leaking
    # requests. Unlike Playwright request interception it leaves the HTTP cache
    # enabled. Rules are first-match-wins, so the excludes and the MAPs above
    # take precedence.
    resolver_rules.push(
      "EXCLUDE localhost",
      "EXCLUDE *.localhost",
      "EXCLUDE #{Capybara.server_host}",
    )
    if ENV["S3_SYSTEM_TEST_ENDPOINT"].present?
      s3_system_test_domain = URI(ENV.fetch("S3_SYSTEM_TEST_ENDPOINT")).host
      resolver_rules.push("EXCLUDE #{s3_system_test_domain}", "EXCLUDE *.#{s3_system_test_domain}")
    end
    # Hosts a spec opted into via `allow_network:` resolve normally; everything
    # else falls through to NXDOMAIN.
    allow_network.each { |host| resolver_rules.push("EXCLUDE #{host}") }
    resolver_rules.push("MAP * ~NOTFOUND")

    base_args << "--host-resolver-rules=#{resolver_rules.join(",")}"

    # A file that contains just a list of paths like so:
    #
    # /home/me/.config/google-chrome/Default/Extensions/bmdblncegkenkacieihfhpjfppoconhi/4.9.1_0
    #
    # These paths can be found for each individual extension via the
    # chrome://extensions/ page.
    if ENV["CHROME_LOAD_EXTENSIONS_MANIFEST"].present?
      File
        .readlines(ENV["CHROME_LOAD_EXTENSIONS_MANIFEST"])
        .each { |path| base_args << "--load-extension=#{path}" }
    end

    if ENV["CHROME_DISABLE_FORCE_DEVICE_SCALE_FACTOR"].blank?
      base_args << "--force-device-scale-factor=#{device_scale_factor}"
    end

    base_args + args
  end
  private_class_method :apply_base_chrome_args,
                       :register_chrome,
                       :allow_network_hosts,
                       :device_scale_factor,
                       :hidpi_options
end

RSpec.configure do |config|
  config.before(:suite) do
    if ENV["CAPYBARA_DEFAULT_MAX_WAIT_TIME"].present?
      Capybara.default_max_wait_time = ENV["CAPYBARA_DEFAULT_MAX_WAIT_TIME"].to_i
    else
      Capybara.default_max_wait_time = 4
    end

    Capybara.threadsafe = true
    Capybara.disable_animation = true

    # Click offsets is calculated from top left of element
    Capybara.w3c_click_offset = false

    Capybara.configure do |capybara_config|
      capybara_config.server_host = ENV["CAPYBARA_SERVER_HOST"].presence || "localhost"

      capybara_config.server_port =
        (ENV["CAPYBARA_SERVER_PORT"].presence || "31_337").to_i + ENV["TEST_ENV_NUMBER"].to_i
    end
  end
end
