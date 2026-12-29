# frozen_string_literal: true

require "stylesheet/importer"

module Stylesheet
  class Compiler
    ASSET_ROOT = "#{Rails.root.join("app/assets/stylesheets")}" unless defined?(ASSET_ROOT)

    def self.compile_asset(asset, options = {})
      importer = Importer.new(options)
      file = importer.prepended_scss
      filename = "_#{asset}_entrypoint.scss"

      if Importer::THEME_TARGETS.include?(asset.to_s)
        filename = "theme_#{options[:theme_id]}.scss"
        file += options[:theme_variables].to_s
        file += importer.theme_import(asset)
      elsif plugin_asset_info = Importer.plugin_assets[asset.to_s]
        options[:load_paths] = [] if options[:load_paths].nil?

        plugin_assets = plugin_asset_info[:stylesheets]
        plugin_path = plugin_asset_info[:plugin_path]
        options[:load_paths] << plugin_path

        plugin_assets.each do |src|
          options[:load_paths] << File.expand_path(File.dirname(src))
          if src.end_with?(".scss")
            file += "@import \"#{src}\";\n"
          else
            file += File.read(src)
          end
        end
      else # Core asset
        file += "@import \"#{asset}\";\n"

        case asset.to_s
        when *Importer::FONT_TARGETS
          file += importer.font
        when "wizard"
          file += importer.wizard_fonts
        when Stylesheet::Manager::COLOR_SCHEME_STYLESHEET
          file += importer.import_color_definitions
          file += importer.import_wcag_overrides
          file += importer.font
        end
      end

      compile(file, filename, options)
    end

    def self.compile(stylesheet, filename, options = {})
      source_map_file = options[:source_map_file] || "#{filename.sub(".scss", "")}.css.map"

      load_paths = [ASSET_ROOT]
      load_paths += options[:load_paths] if options[:load_paths]

      with_test_cache(
        stylesheet:,
        filename:,
        source_map_file:,
        load_paths:,
        rtl: !!options[:rtl],
      ) do
        silence_deprecations = %w[color-functions import global-builtin if-function]
        fatal_deprecations = []

        engine =
          SassC::Engine.new(
            stylesheet,
            filename: filename,
            style: :compressed,
            charset: false,
            source_map_file: source_map_file,
            source_map_contents: true,
            load_paths: load_paths,
            silence_deprecations:,
            fatal_deprecations:,
            quiet: ENV["QUIET_SASS_DEPRECATIONS"] == "1",
          )

        result = engine.render

        source_map = engine.source_map
        source_map.force_encoding("UTF-8")

        result, source_map =
          AssetProcessor.new.post_css(
            css: result,
            map: source_map,
            source_map_file: source_map_file,
          )

        if options[:rtl]
          require "rtlcss"
          [Rtlcss.flip_css(result), nil]
        else
          [result, source_map]
        end
      end
    end

    def self.with_test_cache(stylesheet:, filename:, source_map_file:, load_paths:, rtl:)
      cache_dir_path = ENV["DISCOURSE_TEST_STYLESHEET_CACHE_DIR"].presence
      return yield unless Rails.env.test? && cache_dir_path && cacheable_load_paths?(load_paths)

      cache_dir = Pathname.new(cache_dir_path)
      key =
        Digest::SHA1.hexdigest(
          [
            Stylesheet::Manager.fs_asset_cachebuster,
            filename,
            source_map_file,
            load_paths.join("\0"),
            rtl ? "1" : "0",
            stylesheet,
          ].join("\0"),
        )
      css_path = cache_dir.join("#{key}.css").to_s
      map_path = cache_dir.join("#{key}.map").to_s

      cached = read_test_cache(css_path:, map_path:, rtl:)
      return cached if cached

      FileUtils.mkdir_p(cache_dir)
      File.open(cache_dir.join("#{key}.lock"), File::CREAT | File::RDWR) do |lock|
        lock.flock(File::LOCK_EX)

        cached = read_test_cache(css_path:, map_path:, rtl:)
        return cached if cached

        result, source_map = yield
        write_test_cache_file(map_path, source_map) if source_map
        write_test_cache_file(css_path, result)
        [result, source_map]
      end
    end
    private_class_method :with_test_cache

    def self.write_test_cache_file(path, content)
      temp_path = "#{path}.#{Process.pid}.#{SecureRandom.hex(4)}.tmp"
      File.write(temp_path, content)
      File.rename(temp_path, path)
    ensure
      File.delete(temp_path) if temp_path && File.exist?(temp_path)
    end
    private_class_method :write_test_cache_file

    def self.read_test_cache(css_path:, map_path:, rtl:)
      return unless File.exist?(css_path)

      css = File.read(css_path, encoding: Encoding::UTF_8)
      source_map = File.read(map_path, encoding: Encoding::UTF_8) if !rtl && File.exist?(map_path)
      [css, source_map]
    rescue Errno::ENOENT
      nil
    end
    private_class_method :read_test_cache

    def self.cacheable_load_paths?(load_paths)
      root = Rails.root.to_s
      fixtures = Rails.root.join("spec/fixtures").to_s
      load_paths.all? do |path|
        expanded = File.expand_path(path)
        (expanded == root || expanded.start_with?("#{root}/")) && expanded != fixtures &&
          !expanded.start_with?("#{fixtures}/")
      end
    end
    private_class_method :cacheable_load_paths?
  end
end
