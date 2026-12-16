# frozen_string_literal: true

desc "run headless Chromium smoke tests on current build"
task "smoke:test" do
  system("pnpm install", exception: true)
  system("pnpm playwright-install", exception: true)

  require "#{Rails.root.join("config/environment")}"
  url = ENV["URL"] || Discourse.base_url

  puts "Testing: #{url}"

  uri = URI(url)
  request = FinalDestination::HTTP::Get.new(uri)

  if ENV["AUTH_USER"] && ENV["AUTH_PASSWORD"]
    request.basic_auth(ENV["AUTH_USER"], ENV["AUTH_PASSWORD"])
  end

  dir = ENV["SMOKE_TEST_SCREENSHOT_PATH"] || "tmp/smoke-test-screenshots"
  FileUtils.mkdir_p(dir) unless Dir.exist?(dir)

  wait = ENV["WAIT_FOR_URL"].to_i

  success = false
  code = nil
  retries = 0

  loop do
    response =
      FinalDestination::HTTP.start(
        uri.hostname,
        uri.port,
        use_ssl: uri.scheme == "https",
        allow_private_addresses: true,
        allow_custom_ports: true,
        allow_ip_addresses: true,
      ) { |http| http.request(request) }

    success = response.code == "200"
    code = response.code

    if !success && wait > 0
      sleep 5
      wait -= 5
      retries += 1
    else
      break
    end
  end

  raise "TRIVIAL GET FAILED WITH #{code}: retried #{retries} times" if !success

  results = +""

  node_arguments = []
  node_arguments << "--inspect-brk" if ENV["DEBUG_NODE"]
  node_arguments << "#{Rails.root.join("test/smoke-test.mjs")}"
  node_arguments << url

  IO
    .popen("node #{node_arguments.join(" ")}")
    .each do |line|
      puts line
      results << line
    end

  raise "FAILED" if results !~ /ALL PASSED/
end
