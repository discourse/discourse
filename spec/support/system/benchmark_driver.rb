# frozen_string_literal: true

module BenchmarkSystemDriver
  ADAPTER = ENV.fetch("DISCOURSE_BENCHMARK_DRIVER")
  unless %w[mini playwright].include?(ADAPTER)
    raise ArgumentError, "DISCOURSE_BENCHMARK_DRIVER must be mini or playwright"
  end

  unless ENV.fetch("DISCOURSE_SYSTEM_BROWSER", "chromium") == "chromium" &&
           ENV.fetch("SYSTEM_TEST_HEADLESS", "1") == "1"
    raise ArgumentError, "The benchmark requires headless Chromium"
  end

  SHELL = File.realpath(ENV.fetch("CHROMIUM_HEADLESS_SHELL_PATH"))
  unless File.executable?(SHELL) && File.basename(SHELL) == "chrome-headless-shell"
    raise ArgumentError, "CHROMIUM_HEADLESS_SHELL_PATH must identify Chrome Headless Shell"
  end

  def playwright_benchmark?
    ADAPTER == "playwright"
  end

  def register!(example)
    return super unless playwright_benchmark?

    name = driver_for(example)
    mobile = !!example.metadata[:mobile]
    viewport = mobile ? { width: 390, height: 664 } : { width: 1400, height: 1400 }
    args =
      apply_base_chrome_args(
        allow_network: allow_network_hosts(example),
        use_script_cache: true,
        unthrottled_frames: ENV["DISCOURSE_SYSTEM_TEST_UNTHROTTLED_FRAMES"] == "1",
      )
    options = {
      browser_type: :chromium,
      channel: :"chromium-headless-shell",
      executablePath: SHELL,
      playwright_cli_executable_path: ENV.fetch("PLAYWRIGHT_CLI_EXECUTABLE_PATH"),
      headless: true,
      acceptDownloads: true,
      downloadsPath: Downloads::FOLDER.to_s,
      slowMo: ENV["SYSTEM_TEST_SLOW_MO_MS"].to_i,
      logger: Logger.new(IO::NULL),
      colorScheme: example.metadata[:color_scheme],
      viewport: viewport,
      deviceScaleFactor: mobile ? 3 : device_scale_factor,
      isMobile: mobile,
      hasTouch: mobile,
      userAgent: (SystemDrivers::MOBILE_USER_AGENT if mobile),
      args: args,
    }.compact
    Capybara.register_driver(name) { |app| BenchmarkPlaywright::Driver.new(app, **options) }
    Capybara.default_driver = name
  end

  def use_headless_shell?(_example)
    true
  end

  private

  def chromium_headless_shell?(_example)
    true
  end

  def chromium_headless_shell_executable
    SHELL
  end
end

SystemDrivers.singleton_class.prepend(BenchmarkSystemDriver)

if SystemDrivers.playwright_benchmark?
  require "capybara-playwright-driver"
  require_relative "playwright_benchmark/adapter"
  require_relative "playwright_benchmark/browser_profile"
  require_relative "playwright_benchmark/playwright_page_reuse"
  require_relative "playwright_benchmark/capybara_patches"
  require_relative "playwright_benchmark/playwright_rpc_metadata"
end
