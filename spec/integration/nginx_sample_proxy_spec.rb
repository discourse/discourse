# frozen_string_literal: true

require "capybara/rails"
require "puma"
require "rack/sendfile"

RSpec.describe "Nginx sample proxy" do
  before { skip "nginx executable not found" unless NginxTestProxy.available? }

  context "with the default Rails upstream" do
    before do
      rails_server = Capybara::Server.new(Capybara.app).boot
      @proxy = NginxTestProxy.new(upstream_port: rails_server.port).start
      SiteSetting.force_hostname = "127.0.0.1"
      SiteSetting.port = @proxy.port
    end

    after { @proxy&.stop }

    it "uses the sample config's special routes", :aggregate_failures do
      expect(@proxy.get("/favicon.ico").code).to eq("204")
      expect(@proxy.get("/backups/private.tar.gz").code).to eq("404")

      access_log = @proxy.access_log
      expect(@proxy.get("/srv/status").code).to eq("200")
      expect(@proxy.access_log).to eq(access_log)
    end

    it "routes dynamic requests through the @discourse fallback", :aggregate_failures do
      response = @proxy.get("/latest.json")

      expect(response).to be_a(Net::HTTPSuccess)
      expect(response["X-Nginx-Discourse-Fallback"]).to eq("true")
    end
  end

  context "with internal download and backup locations" do
    let(:backup_payload) { "backup-archive-secret-contents" }
    let(:upload_payload) { "restricted-upload-contents" }

    around do |example|
      Dir.mktmpdir("nginx-public-") do |public_dir|
        File.chmod(0o755, public_dir)
        @public_dir = public_dir
        FileUtils.mkdir_p(File.join(public_dir, "backups", "default"))
        FileUtils.mkdir_p(File.join(public_dir, "uploads", "default", "original", "1X"))
        FileUtils.mkdir_p(File.join(public_dir, "forum"))

        File.write(
          File.join(public_dir, "backups", "default", "site-backup.tar.gz"),
          backup_payload,
        )
        File.write(
          File.join(public_dir, "uploads", "default", "original", "1X", "private doc.txt"),
          upload_payload,
        )
        FileUtils.ln_s("../backups", File.join(public_dir, "forum", "backups"))
        FileUtils.ln_s("../uploads", File.join(public_dir, "forum", "uploads"))

        example.run
      end
    end

    def with_accel_proxy(subfolder: nil, server_outlet_config: nil)
      prefix = subfolder ? "/#{subfolder.gsub(%r{\A/+|/+\z}, "")}" : ""
      expected_mapping = "#{@public_dir}/=/downloads/"
      backup_file = File.join(@public_dir, "backups", "default", "site-backup.tar.gz")
      upload_file =
        File.join(@public_dir, prefix, "uploads", "default", "original", "1X", "private doc.txt")

      inner_app =
        lambda do |env|
          case env["PATH_INFO"]
          when "#{prefix}/admin/backups/site-backup.tar.gz"
            if env["HTTP_X_SENDFILE_TYPE"] == "X-Accel-Redirect" &&
                 env["HTTP_X_ACCEL_MAPPING"] == expected_mapping
              [
                200,
                {
                  "content-type" => "application/gzip",
                  "content-length" => File.size(backup_file).to_s,
                },
                File.open(backup_file, "rb"),
              ]
            else
              [500, {}, ["missing sendfile headers"]]
            end
          when "#{prefix}/uploads/default/original/1X/private%20doc.txt"
            if env["HTTP_X_SENDFILE_TYPE"] == "X-Accel-Redirect" &&
                 env["HTTP_X_ACCEL_MAPPING"] == expected_mapping
              [
                200,
                {
                  "content-type" => "text/plain",
                  "content-disposition" => "attachment",
                  "content-length" => File.size(upload_file).to_s,
                },
                File.open(upload_file, "rb"),
              ]
            else
              [500, {}, ["missing sendfile headers"]]
            end
          when "#{prefix}/admin/backups/indirect-redirect"
            [
              200,
              { "X-Accel-Redirect" => "/forum/downloads/backups/default/site-backup.tar.gz" },
              [""],
            ]
          else
            [500, {}, ["unexpected fixture path: #{env["PATH_INFO"]}"]]
          end
        end

      rack_app = Rack::Sendfile.new(inner_app, "X-Accel-Redirect")
      server = Puma::Server.new(rack_app)
      server.add_tcp_listener("127.0.0.1", 0)
      port = server.connected_ports.first
      server.run

      proxy =
        NginxTestProxy.new(
          upstream_port: port,
          public_path: @public_dir,
          subfolder: subfolder,
          server_outlet_config: server_outlet_config,
        ).start

      yield proxy
    ensure
      proxy&.stop
      server&.stop(true)
    end

    it "serves upstream X-Accel-Redirect downloads while blocking direct access",
       :aggregate_failures do
      with_accel_proxy do |accel_proxy|
        expect(accel_proxy.get("/downloads/backups/default/site-backup.tar.gz").code).to eq("404")
        expect(accel_proxy.get("/backups/default/site-backup.tar.gz").code).to eq("404")

        backup_response = accel_proxy.get("/admin/backups/site-backup.tar.gz")
        expect(backup_response.code).to eq("200")
        expect(backup_response.body).to eq(backup_payload)

        head_response = accel_proxy.head("/admin/backups/site-backup.tar.gz")
        expect(head_response.code).to eq("200")
        expect(head_response["Content-Length"]).to eq(backup_payload.bytesize.to_s)

        range_response =
          accel_proxy.get("/admin/backups/site-backup.tar.gz", headers: { "Range" => "bytes=0-5" })
        expect(range_response.code).to eq("206")
        expect(range_response.body).to eq(backup_payload[0..5])

        upload_response = accel_proxy.get("/uploads/default/original/1X/private%20doc.txt")
        expect(upload_response.code).to eq("200")
        expect(upload_response.body).to eq(upload_payload)
        expect(upload_response["Content-Disposition"]).to eq("attachment")
      end
    end

    it "blocks subfolder rewrites from reaching internal download and backup locations",
       :aggregate_failures do
      server_outlet = <<~NGINX
        root $public;
        location ~ ^/downloads/(.*)$ {
          alias $public/$1;
        }
      NGINX

      with_accel_proxy(subfolder: "/forum", server_outlet_config: server_outlet) do |accel_proxy|
        blocked_paths = %w[
          /downloads/backups/default/site-backup.tar.gz
          /forum/downloads/backups/default/site-backup.tar.gz
          /forum/downloads/forum/backups/default/site-backup.tar.gz
          /forum/downloads/uploads/default/original/1X/private%20doc.txt
          /forumdownloads/backups/default/site-backup.tar.gz
          /forum/backups/default/site-backup.tar.gz
          /forum/admin/backups/indirect-redirect
        ]

        blocked_paths.each do |path|
          response = accel_proxy.get(path)
          expect(response.code).to eq("404"), "expected 404 for #{path}, got #{response.code}"
          expect(response.body).not_to include(backup_payload)
          expect(response.body).not_to include(upload_payload)
        end

        expect(accel_proxy.head("/forum/downloads/backups/default/site-backup.tar.gz").code).to eq(
          "404",
        )

        spoofed_response =
          accel_proxy.get(
            "/forum/downloads/backups/default/site-backup.tar.gz",
            headers: {
              "X-Accel-Redirect" => "/downloads/backups/default/site-backup.tar.gz",
            },
          )
        expect(spoofed_response.code).to eq("404")
        expect(spoofed_response.body).not_to include(backup_payload)
      end
    end

    it "serves legitimate upstream X-Accel-Redirect downloads on subfolder installs",
       :aggregate_failures do
      with_accel_proxy(subfolder: "/forum") do |accel_proxy|
        backup_response = accel_proxy.get("/forum/admin/backups/site-backup.tar.gz")
        expect(backup_response.code).to eq("200")
        expect(backup_response.body).to eq(backup_payload)

        upload_response = accel_proxy.get("/forum/uploads/default/original/1X/private%20doc.txt")
        expect(upload_response.code).to eq("200")
        expect(upload_response.body).to eq(upload_payload)
        expect(upload_response["Content-Disposition"]).to eq("attachment")
      end
    end
  end
end
