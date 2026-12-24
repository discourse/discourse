# frozen_string_literal: true

require "rails_helper"

RSpec.describe DiscourseAi::Agents::ToolRunner do
  fab!(:llm_model) { Fabricate(:llm_model, name: "claude-2") }
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }

  fab!(:bot_user) { Discourse.system_user }

  def create_tool(script:)
    AiTool.create!(
      name: "test #{SecureRandom.uuid}",
      tool_name: "test_#{SecureRandom.uuid.underscore}",
      description: "test",
      parameters: [{ name: "query", type: "string", description: "perform a search" }],
      script: script,
      created_by_id: 1,
      summary: "Test tool summary",
    )
  end

  before { enable_current_plugin }

  describe "HTTP operations" do
<<<<<<< refs/backport/target
=======
    it "allows image tools to receive a compressed Base64 image above the default body limit" do
      WebMock.enable!(except: [:final_destination])
      FinalDestination::SSRFDetector.stubs(:lookup_and_filter_ips).returns(["127.0.0.1"])
      image = Base64.strict_encode64("x" * 4.megabytes)
      gzip = ActiveSupport::Gzip.compress({ image: image }.to_json)
      server = TCPServer.new("127.0.0.1", 0)
      SiteSetting.s3_endpoint = "http://example.com:#{server.addr[1]}"
      GlobalSetting.stubs(:allowed_internal_hosts).returns("example.com")
      responder =
        Thread.new do
          2.times do
            client = server.accept
            client.readpartial(4096)
            client.write(
              "HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nContent-Length: #{gzip.bytesize}\r\n\r\n",
            )
            client.write(gzip)
          ensure
            client&.close
          end
        end

      tool = create_tool(script: <<~JS)
        function invoke() {
          const response = http.post("http://example.com:#{server.addr[1]}/image", { body: "{}" });
          return response.body.length;
        }
      JS
      expect { tool.runner({}, llm: nil, bot_user: nil).invoke }.to raise_error(
        QuickRacer::ScriptError,
        "HTTP request failed: response is too large",
      )
      tool.update_column(:is_image_generation_tool, true)
      expect(tool.runner({}, llm: nil, bot_user: nil).invoke).to eq(
        { image: image }.to_json.bytesize,
      )
    ensure
      responder&.kill&.join
      server&.close
      WebMock.enable!
    end

>>>>>>> refs/backport/source
    describe "failed requests" do
      def request_error(url)
        tool = create_tool(script: <<~JS)
          function invoke() {
            try { http.get(#{url.to_json}); } catch (e) { return e.message; }
          }
        JS
        tool.runner({}, llm: nil, bot_user: nil).invoke
      end

      it "shows the script a generic message for each kind of failure" do
        stub_request(:get, "https://example.com/slow").to_timeout
        stub_request(:get, "https://example.com/refused").to_raise(
          Errno::ECONNREFUSED.new("connect(2) for 10.0.0.1:443"),
        )
        stub_request(:get, "https://example.com/tls").to_raise(
          OpenSSL::SSL::SSLError.new("certificate verify failed for internal.example"),
        )

        expect(request_error("https://example.com/slow")).to eq("HTTP request failed: timed out")
        expect(request_error("https://example.com/refused")).to eq(
          "HTTP request failed: could not connect",
        )
        expect(request_error("https://example.com/tls")).to eq("HTTP request failed: TLS error")
        expect(request_error("ftp://example.com/file")).to eq(
          "HTTP request failed: URL is invalid or blocked",
        )
        expect(request_error("https://10.0.0.1/")).to eq(
          "HTTP request failed: URL is invalid or blocked",
        )
      end

      it "hides blocked addresses that a hostname resolves to" do
        WebMock.enable!(except: [:final_destination])
        FinalDestination::SSRFDetector.stubs(:lookup_ips).returns(["10.0.0.1"])

        expect(request_error("https://internal.example.com/")).to eq(
          "HTTP request failed: URL is invalid or blocked",
        )
      ensure
        WebMock.enable!
      end

      it "raises the error when the script doesn't catch it" do
        stub_request(:get, "https://example.com/slow").to_timeout
        tool = create_tool(script: <<~JS)
          function invoke() { return http.get("https://example.com/slow"); }
        JS

        expect { tool.runner({}, llm: nil, bot_user: nil).invoke }.to raise_error(
          QuickRacer::ScriptError,
          "HTTP request failed: timed out",
        )
      end
    end

    it "replaces invalid UTF-8 in text responses" do
      tool = create_tool(script: <<~JS)
        function invoke(params) {
          return http.get("https://example.com/latin1").body;
        }
      JS
      stub_request(:get, "https://example.com/latin1").to_return(status: 200, body: "caf\xE9".b)

      expect(tool.runner({}, llm: nil, bot_user: nil).invoke).to eq("caf\uFFFD")
    end

    it "can base64 encode binary HTTP responses" do
      binary_data = (0..255).map(&:chr).join
      expected_base64 = Base64.strict_encode64(binary_data)

      script = <<~JS
        function invoke(params) {
          const result = http.post("https://example.com/binary", {
            body: "test",
            base64Encode: true
          });
          return result.body;
        }
      JS

      tool = create_tool(script: script)
      runner = tool.runner({}, llm: nil, bot_user: nil)

      stub_request(:post, "https://example.com/binary").to_return(
        status: 200,
        body: binary_data,
        headers: {
        },
      )

      result = runner.invoke

      expect(result).to eq(expected_base64)
      expect(Base64.strict_decode64(result).bytes).to eq((0..255).to_a)
    end

    it "can base64 encode binary GET responses" do
      binary_data = (0..255).map(&:chr).join
      expected_base64 = Base64.strict_encode64(binary_data)

      script = <<~JS
        function invoke(params) {
          const result = http.get("https://example.com/binary", {
            base64Encode: true
          });
          return result.body;
        }
      JS

      tool = create_tool(script: script)
      runner = tool.runner({}, llm: nil, bot_user: nil)

      stub_request(:get, "https://example.com/binary").to_return(
        status: 200,
        body: binary_data,
        headers: {
        },
      )

      result = runner.invoke

      expect(result).to eq(expected_base64)
      expect(Base64.strict_decode64(result).bytes).to eq((0..255).to_a)
    end

    it "can perform HTTP requests with various verbs" do
      %i[post put delete patch].each do |verb|
        script = <<~JS
        function invoke(params) {
          result = http.#{verb}("https://example.com/api",
            {
              headers: { TestHeader: "TestValue" },
              body: JSON.stringify({ data: params.data })
            }
          );

          return result.body;
        }
      JS

        tool = create_tool(script: script)
        runner = tool.runner({ "data" => "test data" }, llm: nil, bot_user: nil)

        stub_request(verb, "https://example.com/api").with(
          body: "{\"data\":\"test data\"}",
          headers: {
            "Accept" => "*/*",
            "Testheader" => "TestValue",
            "User-Agent" => "Discourse AI Bot 1.0 (https://www.discourse.org)",
          },
        ).to_return(status: 200, body: "Success", headers: {})

        result = runner.invoke

        expect(result).to eq("Success")
      end
    end

    it "can perform GET HTTP requests, with 1 param" do
      script = <<~JS
        function invoke(params) {
          result = http.get("https://example.com/" + params.query);
          return result.body;
        }
      JS

      tool = create_tool(script: script)
      runner = tool.runner({ "query" => "test" }, llm: nil, bot_user: nil)

      stub_request(:get, "https://example.com/test").with(
        headers: {
          "Accept" => "*/*",
          "User-Agent" => "Discourse AI Bot 1.0 (https://www.discourse.org)",
        },
      ).to_return(status: 200, body: "Hello World", headers: {})

      result = runner.invoke

      expect(result).to eq("Hello World")
    end

    it "is limited to MAX http requests" do
      script = <<~JS
        function invoke(params) {
          let i = 0;
          while (i < 21) {
            http.get("https://example.com/");
            i += 1;
          }
          return "will not happen";
        }
        JS

      tool = create_tool(script: script)
      runner = tool.runner({}, llm: nil, bot_user: nil)

      stub_request(:get, "https://example.com/").to_return(
        status: 200,
        body: "Hello World",
        headers: {
        },
      )

      expect { runner.invoke }.to raise_error(DiscourseAi::Agents::ToolRunner::TooManyRequestsError)
    end

    it "can perform GET HTTP requests" do
      script = <<~JS
        function invoke(params) {
          result = http.get("https://example.com/" + params.query,
            { headers: { TestHeader: "TestValue" } }
          );

          return result.body;
        }
      JS

      tool = create_tool(script: script)
      runner = tool.runner({ "query" => "test" }, llm: nil, bot_user: nil)

      stub_request(:get, "https://example.com/test").with(
        headers: {
          "Accept" => "*/*",
          "Testheader" => "TestValue",
          "User-Agent" => "Discourse AI Bot 1.0 (https://www.discourse.org)",
        },
      ).to_return(status: 200, body: "Hello World", headers: {})

      result = runner.invoke

      expect(result).to eq("Hello World")
    end

    it "uses plain HTTP for the configured S3 endpoint on a custom port" do
      SiteSetting.s3_endpoint = "http://minio.local:9000"
      GlobalSetting.stubs(:allowed_internal_hosts).returns("minio.local")
      script = <<~JS
        function invoke(params) {
          return http.get("http://minio.local:9000/bucket/file.txt").body;
        }
      JS
      stub_request(:get, "http://minio.local:9000/bucket/file.txt").to_return(
        status: 200,
        body: "stored file",
      )
      runner = create_tool(script: script).runner({}, llm: nil, bot_user: nil)

      expect(runner.invoke).to eq("stored file")
    end

    it "does not time out on slow HTTP requests" do
      script = <<~JS
        function invoke(params) {
          result = http.get("https://example.com/" + params.query,
            { headers: { TestHeader: "TestValue" } }
          );

          return result.body;
        }
      JS

      tool = create_tool(script: script)
      runner = tool.runner({ "query" => "test" }, llm: nil, bot_user: nil)

      stub_request(:get, "https://example.com/test").to_return do
        sleep 0.01
        { status: 200, body: "Hello World", headers: {} }
      end

      tool = create_tool(script: script)
      runner = tool.runner({ "query" => "test" }, llm: nil, bot_user: nil)

      runner.timeout = 10

      result = runner.invoke

      expect(result).to eq("Hello World")
    end
  end
end
