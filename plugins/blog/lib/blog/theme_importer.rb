# frozen_string_literal: true

require "compression/safe_zip_reader"

module ::Blog
  # Reads a theme from an archive or a Git repository without saving it.
  class ThemeImporter
    MANIFEST = "blog-theme.json"
    MANIFEST_VERSIONS = [1, 2].freeze
    MAX_MANIFEST_BYTES = 4096
    MAX_ARCHIVE_ENTRIES = 1000

    InvalidTheme = Class.new(StandardError)
    ImportedTheme = Data.define(:attributes, :source, :assets)

    class GitSource < ThemeStore::GitImporter
      def import!
        # Blog sources do not use framework compatibility refs or additional fetches.
        clone!
      end

      protected

      def redirected_uri
        uri = super
        raise_import_error! unless uri.scheme == "https"
        uri
      end

      def clone_args(url, config = {})
        super(
          url,
          config.merge(
            "protocol.allow" => "never",
            "protocol.https.allow" => "always",
            "http.sslVerify" => "true",
          ),
        )
      end
    end

    # Reads an archive, whose files may sit inside one enclosing directory.
    class Archive
      def initialize(reader)
        @reader = reader
      end

      def read_entry(name, max_bytes:, required: false)
        @reader.read_entry(name, max_bytes:, required:)
      rescue Compression::SafeZipReader::EntryTooLargeError
        raise InvalidTheme, I18n.t("blog.themes.file_too_large", file: name)
      end

      def asset_paths
        manifest = @reader.find_entry(MANIFEST)
        return [] if !manifest
        folder = "#{manifest.name.delete_suffix(MANIFEST)}#{ThemeAssets::FOLDER}/"
        @reader.entries.filter_map do |entry|
          entry.name.delete_prefix(folder) if entry.file? && entry.name.start_with?(folder)
        end
      end
    end

    # Reads a checkout through the same interface as an archive.
    class Checkout
      def initialize(importer)
        @importer = importer
      end

      def asset_paths
        folder = @importer.real_path(ThemeAssets::FOLDER)
        return [] if !folder&.start_with?("#{@importer.temp_folder}/")
        Dir.glob("**/*", base: folder).select { |path| File.file?(File.join(folder, path)) }
      end

      def read_entry(name, max_bytes:, required: false)
        path = contained_file(name)
        if !path
          raise InvalidTheme, I18n.t("blog.themes.manifest_invalid") if required
          return
        end
        if File.size(path) > max_bytes
          raise InvalidTheme, I18n.t("blog.themes.file_too_large", file: name)
        end
        File.read(path)
      end

      private

      # Symlinks must not escape the checkout.
      def contained_file(name)
        path = @importer.real_path(name)
        return if !path&.start_with?("#{@importer.temp_folder}/")
        path if File.file?(path)
      end
    end

    # Reads a theme folder shipped with the plugin.
    class Directory
      def initialize(root)
        @root = root
      end

      def read_entry(name, max_bytes:, required: false)
        path = File.join(@root, name)
        if !File.file?(path)
          raise InvalidTheme, I18n.t("blog.themes.manifest_invalid") if required
          return
        end
        if File.size(path) > max_bytes
          raise InvalidTheme, I18n.t("blog.themes.file_too_large", file: name)
        end
        File.read(path)
      end
    end

    def self.read_directory(path)
      read_attributes(Directory.new(path))
    end

    def self.read_archive(path)
      Compression::SafeZipReader.open(path, max_entries: MAX_ARCHIVE_ENTRIES) do |reader|
        files = Archive.new(reader)
        ImportedTheme.new(
          attributes: read_attributes(files),
          source: nil,
          assets: read_assets(files),
        )
      end
    rescue Compression::SafeZipReader::Error, Zip::Error, Zlib::Error
      raise InvalidTheme, I18n.t("blog.themes.archive_invalid")
    end

    def self.read_repository(repository, branch:)
      git = GitSource.new(repository, branch:)
      git.import!
      files = Checkout.new(git)
      ImportedTheme.new(
        attributes: read_attributes(files),
        source: {
          "repository" => repository,
          "branch" => branch,
          "commit" => git.version,
        },
        assets: read_assets(files),
      )
    ensure
      git&.cleanup!
    end

    def self.read_attributes(files)
      manifest = read_manifest(files)
      attributes = manifest.slice("name", *BlogTheme::COLOR_FIELDS)
      attributes["css"] = read(files, "blog.css", BlogTheme::MAX_CODE_BYTES)
      attributes["javascript"] = read(files, "blog.js", BlogTheme::MAX_CODE_BYTES)
      return attributes if manifest["version"] == 1

      TemplateRenderer::PAGES.each do |page|
        attributes["template_#{page}"] = read(
          files,
          "templates/#{page}.liquid",
          TemplateRenderer::MAX_TEMPLATE_BYTES,
        )
      end
      attributes
    end
    private_class_method :read_attributes

    # Hidden files, such as the ones a desktop adds to a folder, are left out.
    def self.read_assets(files)
      paths = files.asset_paths.reject { |path| path.split("/").any? { it.start_with?(".") } }
      if paths.size > ThemeAssets::MAX_FILES
        raise InvalidTheme, I18n.t("blog.themes.too_many_assets")
      end

      remaining = ThemeAssets::MAX_TOTAL_BYTES
      paths.sort.to_h do |path|
        if !ThemeAssets.valid_path?(path)
          raise InvalidTheme, I18n.t("blog.themes.asset_invalid", file: path)
        end
        name = "#{ThemeAssets::FOLDER}/#{path}"
        bytes = files.read_entry(name, max_bytes: ThemeAssets::MAX_FILE_BYTES)
        raise InvalidTheme, I18n.t("blog.themes.asset_invalid", file: path) if !bytes
        remaining -= bytes.bytesize
        raise InvalidTheme, I18n.t("blog.themes.assets_too_large") if remaining < 0
        [path, bytes.b]
      end
    end
    private_class_method :read_assets

    def self.read_manifest(files)
      manifest = JSON.parse(read(files, MANIFEST, MAX_MANIFEST_BYTES, required: true))
      return manifest if manifest.is_a?(Hash) && MANIFEST_VERSIONS.include?(manifest["version"])
      raise InvalidTheme, I18n.t("blog.themes.manifest_invalid")
    rescue JSON::ParserError
      raise InvalidTheme, I18n.t("blog.themes.manifest_invalid")
    end
    private_class_method :read_manifest

    def self.read(files, name, max_bytes, required: false)
      files.read_entry(name, max_bytes:, required:)&.force_encoding(Encoding::UTF_8) || ""
    end
    private_class_method :read
  end
end
