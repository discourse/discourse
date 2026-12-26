# frozen_string_literal: true

require "stylesheet/compiler"

RSpec.describe Stylesheet::Manager do
  def manager(theme_id = nil)
    Stylesheet::Manager.new(theme_id: theme_id)
  end

  describe ".precompile_css" do
    let(:core_targets) { %w[common admin wizard common_rtl admin_rtl wizard_rtl] }

    let(:theme_targets) do
      %i[
        common_theme
        desktop_theme
        mobile_theme
        common_theme_rtl
        desktop_theme_rtl
        mobile_theme_rtl
      ]
    end

    before do
      STDERR.stubs(:write)
      StylesheetCache.destroy_all
      default_theme.set_default!
      # the counts below cover these examples' own palettes, not the seeded ones
      ColorScheme.update_all(user_selectable: false)
    end

    after do
      STDERR.unstub(:write)
      Stylesheet::Manager.rm_cache_folder
    end

    fab!(:scheme1) { ColorScheme.create!(name: "scheme1") }
    fab!(:scheme2) { ColorScheme.create!(name: "scheme2") }

    fab!(:user_theme) { Fabricate(:theme, user_selectable: true, color_scheme: scheme1) }
    fab!(:default_theme) { Fabricate(:theme, user_selectable: true, color_scheme: scheme2) }
    fab!(:child_theme) do
      Fabricate(:theme).tap do |t|
        t.component = true
        t.save!
        user_theme.add_relative_theme!(:child, t)
      end
    end
    fab!(:child_theme_with_css) do
      Fabricate(:theme).tap do |t|
        t.component = true
        t.set_field(target: :common, name: :scss, value: "body { background: green }")
        t.save!
        user_theme.add_relative_theme!(:child, t)
        default_theme.add_relative_theme!(:child, t)
      end
    end

    it "generates precompiled CSS - only core" do
      capture_output(:stderr) { Stylesheet::Manager.precompile_css }

      expect(StylesheetCache.pluck(:target)).to contain_exactly(*core_targets)
    end

    it "hydrates core CSS to disk from StylesheetCache without recompiling" do
      capture_output(:stderr) { Stylesheet::Manager.precompile_css }
      Stylesheet::Manager.rm_cache_folder
      expect(Dir["#{Stylesheet::Manager.cache_fullpath}/*.css"]).to be_empty

      Stylesheet::Compiler.expects(:compile_asset).never
      output = capture_output(:stderr) { Stylesheet::Manager.precompile_css }

      expect(output.scan(/\(cached\)/).length).to eq(core_targets.length)
      expect(Dir["#{Stylesheet::Manager.cache_fullpath}/*.css"].length).to eq(core_targets.length)
    end

    it "hydrates theme CSS to disk from StylesheetCache without recompiling" do
      capture_output(:stderr) { Stylesheet::Manager.precompile_theme_css }
      cached_count = StylesheetCache.count
      Stylesheet::Manager.rm_cache_folder
      expect(Dir["#{Stylesheet::Manager.cache_fullpath}/*.css"]).to be_empty

      Stylesheet::Compiler.expects(:compile_asset).never
      output = capture_output(:stderr) { Stylesheet::Manager.precompile_theme_css }

      expect(output).to include("(cached)")
      expect(Dir["#{Stylesheet::Manager.cache_fullpath}/*.css"].length).to eq(cached_count)
    end

    it "generates precompiled CSS - only themes" do
      output = capture_output(:stderr) { Stylesheet::Manager.precompile_theme_css }

      # Ensure we force compile each theme only once
      expect(output.scan(/#{child_theme_with_css.name}/).length).to eq(2) # ltr/rtl
      expect(StylesheetCache.count).to eq(6) # (2 theme with rtl/ltr) + 4 color schemes (2 themes * 2 color schemes (1 base light palette + 1 theme scheme))
    end

    it "generates precompiled CSS - core and themes" do
      Stylesheet::Manager.precompile_css
      Stylesheet::Manager.precompile_theme_css

      results = StylesheetCache.pluck(:target)
      expect(results.size).to eq(12) # 6 core targets + 2 theme (ltr/rtl) + 4 color schemes

      expect(results.count { |target| target =~ /^common_theme_/ }).to eq(2) # ltr/rtl
    end

    it "correctly generates precompiled CSS - core and themes and no default theme" do
      Theme.clear_default!

      Stylesheet::Manager.precompile_css
      Stylesheet::Manager.precompile_theme_css

      results = StylesheetCache.pluck(:target)
      expect(results.size).to eq(14) # 6 core targets + 2 theme rtl/ltr + 6 color schemes

      expect(results).to include("color_definitions_#{scheme1.name}_#{scheme1.id}_#{user_theme.id}")
      expect(results).to include(
        "color_definitions_#{scheme2.name}_#{scheme2.id}_#{default_theme.id}",
      )

      # Check that sourceMappingURL includes __ws parameter
      content = StylesheetCache.last.content
      expect(content).to match(%r{# sourceMappingURL=[^/]+\.css\.map\?__ws=test\.localhost})
    end

    it "generates precompiled CSS with a missing upload" do
      image = file_from_fixtures("logo.png")
      upload = UploadCreator.new(image, "logo.png").create_for(-1)

      ThemeField.create!(
        theme_id: default_theme.id,
        target_id: Theme.targets[:common],
        name: "logo",
        value: "",
        upload_id: upload.id,
        type_id: ThemeField.types[:theme_upload_var],
      )

      default_theme.set_field(
        target: :common,
        name: :scss,
        value: "body { background: url($logo); border: 3px solid green; }",
      )

      default_theme.save!

      upload.destroy!

      Stylesheet::Manager.precompile_theme_css

      manager = manager(default_theme.id)
      theme_builder =
        Stylesheet::Manager::Builder.new(
          target: :common_theme,
          theme: default_theme,
          manager: manager,
        )
      css = File.read(theme_builder.stylesheet_fullpath)
      expect(css).to include("border:3px solid green}")
    end

    context "when there are enabled plugins" do
      let(:plugin1) do
        plugin1 = plugin_from_fixtures("my_plugin")
        plugin1.register_css "body { padding: 1px 2px 3px 4px; }"
        plugin1
      end

      let(:plugin2) do
        plugin2 = plugin_from_fixtures("scss_plugin")
        plugin2
      end

      before do
        Discourse.plugins << plugin1
        Discourse.plugins << plugin2
        plugin1.activate!
        plugin2.activate!
        Stylesheet::Importer.register_imports!
        StylesheetCache.destroy_all
      end

      after do
        Discourse.plugins.delete(plugin1)
        Discourse.plugins.delete(plugin2)
        Stylesheet::Importer.register_imports!
        DiscoursePluginRegistry.reset!
      end

      it "generates LTR and RTL CSS for plugins" do
        output = capture_output(:stderr) { Stylesheet::Manager.precompile_css }

        results = StylesheetCache.pluck(:target)
        expect(results).to contain_exactly(
          *core_targets,
          "my_plugin",
          "my_plugin_rtl",
          "scss_plugin",
          "scss_plugin_rtl",
        )

        expect(output.scan(/my_plugin$/).length).to eq(1)
        expect(output.scan(/my_plugin_rtl$/).length).to eq(1)
        expect(output.scan(/scss_plugin$/).length).to eq(1)
        expect(output.scan(/scss_plugin_rtl$/).length).to eq(1)

        plugin1_ltr_css = StylesheetCache.where(target: "my_plugin").pluck(:content).first
        plugin1_rtl_css = StylesheetCache.where(target: "my_plugin_rtl").pluck(:content).first

        expect(plugin1_ltr_css).to include("body{padding:1px 2px 3px 4px}")
        expect(plugin1_ltr_css).not_to include("body{padding:1px 4px 3px 2px}")
        expect(plugin1_rtl_css).to include("body{padding:1px 4px 3px 2px}")
        expect(plugin1_rtl_css).not_to include("body{padding:1px 2px 3px 4px}")

        plugin2_ltr_css = StylesheetCache.where(target: "scss_plugin").pluck(:content).first
        plugin2_rtl_css = StylesheetCache.where(target: "scss_plugin_rtl").pluck(:content).first

        expect(plugin2_ltr_css).to include(".pull-left{float:left}")
        expect(plugin2_ltr_css).not_to include(".pull-left{float:right}")
        expect(plugin2_rtl_css).to include(".pull-left{float:right}")
        expect(plugin2_rtl_css).not_to include(".pull-left{float:left}")
      end
    end
  end
end
