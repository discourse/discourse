# frozen_string_literal: true

require "capybara/rails"

RSpec.describe "Edge proxy contract" do
  before do
    skip "#{ENV.fetch("EDGE", "nginx")} not available" unless EdgeTestProxy.available?

    rails_server = Capybara::Server.new(Capybara.app).boot
    @proxy = EdgeTestProxy.build(upstream_port: rails_server.port).start
    SiteSetting.force_hostname = "127.0.0.1"
    SiteSetting.port = @proxy.port
  end

  after { @proxy&.stop }

  it "uses the contract's special routes", :aggregate_failures do
    expect(@proxy.get("/favicon.ico").code).to eq("204")
    expect(@proxy.get("/backups/private.tar.gz").code).to eq("404")

    access_log = @proxy.access_log
    expect(@proxy.get("/srv/status").code).to eq("200")
    expect(@proxy.access_log).to eq(access_log)
  end

  it "routes dynamic requests through the Rails fallback", :aggregate_failures do
    response = @proxy.get("/latest.json")

    expect(response).to be_a(Net::HTTPSuccess)
    expect(response[@proxy.dynamic_marker_header]).to be_present
  end
end
