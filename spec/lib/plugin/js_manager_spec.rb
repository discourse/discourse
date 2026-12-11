# frozen_string_literal: true

require "listen"

RSpec.describe Plugin::JsManager do
  describe ".bundle_analysis_assets" do
    let(:directory_name) { "js-manager-spec-plugin-#{SecureRandom.hex(8)}" }
    let(:generated) { Rails.root.join("app/assets/generated/#{directory_name}/js/plugins") }

    before do
      described_class.instance_variable_set(:@production_cache, nil)
      allow(Discourse).to receive(:plugins).and_return([stub(directory_name:)])
    end

    after { FileUtils.rm_rf(generated.dirname.dirname) }

    it "is keyed by the directory name of the plugin the report came from" do
      FileUtils.mkdir_p(generated)
      FileUtils.touch(generated.join("#{directory_name}_bundle-analysis-abc123.digested.json"))

      expect(described_class.bundle_analysis_assets).to eq(
        directory_name => "js/plugins/#{directory_name}_bundle-analysis-abc123.digested.json",
      )
    end

    it "leaves out a plugin that has not written one" do
      expect(described_class.bundle_analysis_assets).to eq({})
    end
  end

  describe ".route_bundle_for_path" do
    let(:manifest) do
      {
        "main" => {
          "routeBundles" => [
            { "url" => "chat/visualizer/*", "fileName" => "visualizer.js" },
            { "url" => "chat/*", "fileName" => "chat.js" },
            { "url" => "u/*/preferences/chat/*", "fileName" => "preferences.js" },
          ],
        },
      }
    end

    before { allow(described_class).to receive(:read_manifest).and_return(manifest) }

    def bundle_for(path)
      described_class.route_bundle_for_path("chat", "main", path)
    end

    it "matches an exact url" do
      expect(bundle_for("chat/visualizer")).to eq("js/plugins/visualizer")
    end

    it "prefers the first matching glob, so a specific url wins over a wildcard covering it" do
      # `chat/visualizer` also matches `chat/*`, but is declared first.
      expect(bundle_for("chat/visualizer")).to eq("js/plugins/visualizer")
      expect(bundle_for("chat/c/some-channel/1")).to eq("js/plugins/chat")
    end

    it "matches the bare parent of a trailing wildcard" do
      expect(bundle_for("chat")).to eq("js/plugins/chat")
    end

    it "does not let a wildcard match a sibling with the same prefix" do
      expect(bundle_for("chatter")).to eq(nil)
    end

    it "matches a wildcard standing in for a dynamic segment" do
      expect(bundle_for("u/bob/preferences/chat")).to eq("js/plugins/preferences")
    end

    it "requires the segments after a wildcard to match" do
      expect(bundle_for("u/bob/preferences/account")).to eq(nil)
      expect(bundle_for("u/bob/preferences")).to eq(nil)
    end

    context "with a splat segment" do
      let(:manifest) do
        { "main" => { "routeBundles" => [{ "url" => "c/**/edit/*", "fileName" => "edit.js" }] } }
      end

      it "matches one segment or many, because a splat eats the rest of the route path" do
        expect(bundle_for("c/announcements/edit")).to eq("js/plugins/edit")
        expect(bundle_for("c/parent/child/5/edit")).to eq("js/plugins/edit")
      end

      it "still requires the segments around it to match" do
        expect(bundle_for("c/announcements/5")).to eq(nil)
        expect(bundle_for("c/edit")).to eq(nil)
        expect(bundle_for("x/announcements/5/edit")).to eq(nil)
      end
    end

    it "returns nothing for an unrelated path" do
      expect(bundle_for("latest")).to eq(nil)
    end

    it "returns nothing when the plugin splits no routes" do
      allow(described_class).to receive(:read_manifest).and_return({ "main" => {} })
      expect(bundle_for("chat")).to eq(nil)
    end
  end

  describe "#watch" do
    let(:listen_options) do
      captured = nil
      allow(Listen).to receive(:to) do |*_dirs, options|
        captured = options
        stub(start: nil, stop: nil)
      end

      manager = described_class.new
      allow(manager).to receive(:compile!)
      manager.watch {}

      captured
    end

    # Listen matches these against the path relative to the watched plugin directory.
    def watched?(relative_path)
      !Listen::Silencer.new(**listen_options).silenced?(Pathname.new(relative_path), :file)
    end

    it "ignores files under the plugin's node_modules" do
      expect(watched?("node_modules/discourse/declarations/app/foo.d.ts")).to eq(false)
    end

    it "ignores files under a nested node_modules" do
      expect(watched?("assets/javascripts/node_modules/foo/index.js")).to eq(false)
    end

    it "watches the plugin's own source files" do
      expect(watched?("assets/javascripts/discourse/components/foo.gjs")).to eq(true)
    end
  end
end
