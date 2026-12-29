# frozen_string_literal: true

module ::Blog
  # The fonts and images a custom theme brings in its assets/ folder. Each file is
  # stored as a theme upload, and the theme document maps its path to that upload.
  class ThemeAssets
    FOLDER = "assets"
    EXTENSIONS = %w[woff2 woff ttf otf png jpg jpeg gif webp avif svg].freeze
    MAX_FILES = 50
    MAX_FILE_BYTES = 4.megabytes
    MAX_TOTAL_BYTES = 10.megabytes
    MAX_PATH_LENGTH = 200
    PATH = %r{\A[a-zA-Z0-9][\w.-]*(/[a-zA-Z0-9][\w.-]*){0,3}\z}
    CSS_URL = %r{url\(\s*(["']?)(?:\./)?#{FOLDER}/([^"')\s]+)\1\s*\)}
    REFERENCE_TARGET = "PluginStoreRow"
    SCREENSHOT = %r{\Ascreenshots/(light|dark)\.(?:png|jpe?g|webp|avif)\z}i
    SVG_DISALLOWED_ELEMENTS =
      "//*[#{UploadCreator::ALLOWED_SVG_ELEMENTS.map { |name| "name()!='#{name}'" }.join(" and ")}]"

    def self.valid_path?(path)
      path.length <= MAX_PATH_LENGTH && path.match?(PATH) &&
        EXTENSIONS.include?(File.extname(path).delete_prefix(".").downcase)
    end

    # @param files [Hash{String => String}] each asset's path and bytes
    # @return [Hash{String => Integer}] each asset's path and upload id
    def self.store(files, user:)
      files.to_h do |path, bytes|
        bytes = clean_svg(path, bytes) if File.extname(path).casecmp?(".svg")
        upload = create_upload(path, bytes, user)
        if upload.errors.any?
          raise ThemeImporter::InvalidTheme,
                I18n.t(
                  "blog.themes.asset_rejected",
                  file: path,
                  error: upload.errors.full_messages.first,
                )
        end
        [path, upload.id]
      end
    end

    # @return [Hash{String => String}] each asset's path and public URL
    def self.urls(theme)
      upload_ids = theme["assets"].presence
      return {} if !upload_ids
      urls = Upload.where(id: upload_ids.values).pluck(:id, :url).to_h
      upload_ids.filter_map { |path, id| [path, public_url(urls[id])] if urls[id] }.to_h
    end

    # A theme shows itself on the admin Themes page with assets/screenshots/light.*
    # and dark.*.
    # @return [Hash{String => String}] the URL for "light" and "dark", where present
    def self.screenshot_urls(theme)
      paths = theme["assets"].to_h.keys.grep(SCREENSHOT)
      return {} if paths.empty?
      urls = self.urls(theme)
      paths.to_h { |path| [path[SCREENSHOT, 1].downcase, urls[path]] }.compact
    end

    # Points every url(assets/...) in the stylesheet at the stored file.
    def self.rewrite_css(css, theme)
      urls = self.urls(theme)
      return css if css.blank? || urls.empty?
      css.gsub(CSS_URL) { urls[$2] ? "url(\"#{urls[$2]}\")" : $& }
    end

    # @return [Hash{String => String}] each asset's path and bytes, for an export
    def self.read(theme)
      upload_ids = theme["assets"].presence
      return {} if !upload_ids
      uploads = Upload.where(id: upload_ids.values).index_by(&:id)
      upload_ids.filter_map { |path, id| [path, bytes_of(uploads[id])] if uploads[id] }.to_h
    end

    # Unreferenced uploads are cleaned up, so each stored theme document holds
    # references to the uploads it uses.
    def self.reference(row_id, theme)
      UploadReference.ensure_exist!(
        upload_ids: theme["assets"].to_h.values,
        target_type: REFERENCE_TARGET,
        target_id: row_id,
      )
    end

    def self.dereference(row_ids)
      UploadReference.where(target_type: REFERENCE_TARGET, target_id: row_ids).delete_all
    end

    # Theme uploads skip the cleaning other SVG uploads get, so the same rules are
    # applied here: only drawing elements stay, without scripts, event handlers or
    # references to anything outside the file.
    def self.clean_svg(path, bytes)
      doc = Nokogiri.XML(bytes)
      if doc.root&.name != "svg"
        raise ThemeImporter::InvalidTheme, I18n.t("blog.themes.asset_invalid", file: path)
      end
      doc.internal_subset&.remove
      doc.external_subset&.remove
      doc.xpath(SVG_DISALLOWED_ELEMENTS).remove
      doc.xpath("//@*[starts-with(name(), 'on')]").remove
      doc.xpath("//@*[local-name()='href'][not(starts-with(., '#'))]").remove
      doc.traverse { |node| node.remove if node.type == Nokogiri::XML::Node::ENTITY_REF_NODE }
      doc.to_s.b
    end
    private_class_method :clean_svg

    def self.public_url(url)
      UrlHelper.absolute(Discourse.store.cdn_url(url))
    end
    private_class_method :public_url

    def self.create_upload(path, bytes, user)
      Tempfile.create(["blog-theme-asset", File.extname(path)], binmode: true) do |file|
        file.write(bytes)
        file.rewind
        UploadCreator.new(file, File.basename(path), for_theme: true).create_for(user.id)
      end
    end
    private_class_method :create_upload

    # The store hands back a path for a local file and an open file for a remote one.
    def self.bytes_of(upload)
      file = Discourse.store.download!(upload)
      File.binread(file.try(:path) || file)
    ensure
      file.try(:close)
    end
    private_class_method :bytes_of
  end
end
