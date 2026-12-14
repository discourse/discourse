# frozen_string_literal: true

require_relative "../support/system/ember_deprecations"

RSpec.describe EmberDeprecations do
  describe ".set_raise_on_deprecation!" do
    around do |example|
      original = ENV["EMBER_RAISE_ON_DEPRECATION"]
      ENV.delete("EMBER_RAISE_ON_DEPRECATION")
      example.run
    ensure
      ENV["EMBER_RAISE_ON_DEPRECATION"] = original
    end

    def run_for(rerun_file_path)
      described_class.set_raise_on_deprecation!(
        instance_double(RSpec::Core::Example, metadata: { rerun_file_path: }),
      )
      ENV["EMBER_RAISE_ON_DEPRECATION"]
    end

    it "raises for core specs, which RSpec locates relative to the root" do
      expect(run_for("./spec/system/topic_spec.rb")).to eq("1")
    end

    it "raises for specs of preinstalled plugins" do
      allow(Discourse).to receive(:preinstalled_plugins).and_return(
        [instance_double(Plugin::Instance, directory_name: "chat")],
      )

      expect(run_for("./plugins/chat/spec/system/chat_spec.rb")).to eq("1")
    end

    it "does not raise for specs of plugins that are not preinstalled" do
      allow(Discourse).to receive(:preinstalled_plugins).and_return([])

      expect(run_for("./plugins/chat/spec/system/chat_spec.rb")).to be_nil
    end
  end

  describe ".record_details" do
    it "records valid unexpected deprecation details" do
      metadata = { expected_js_deprecations: ["expected.deprecation"] }
      logs = [
        {
          message:
            'deprecation_detail:{"id":"reported.deprecation","stack":"stack","reportAtCallSite":true}',
        },
        { message: 'deprecation_detail:{"id":"expected.deprecation","stack":"stack"}' },
        { message: "deprecation_detail:not-json" },
      ]

      described_class.record_details(logs, metadata)

      expect(metadata[:js_deprecation_details]).to eq(
        [{ "id" => "reported.deprecation", "stack" => "stack", "reportAtCallSite" => true }],
      )
    end
  end
end
