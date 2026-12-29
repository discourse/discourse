# frozen_string_literal: true

require "zip"

module ::Blog
  class ThemeExporter
    def self.export(theme)
      files = {
        ThemeImporter::MANIFEST =>
          JSON.pretty_generate(
            theme
              .slice(*BlogTheme::MANIFEST_FIELDS)
              .compact_blank
              .merge("version" => ThemeImporter::MANIFEST_VERSIONS.last),
          ),
        "blog.css" => theme["css"],
        "blog.js" => theme["javascript"],
      }
      TemplateRenderer::PAGES.each do |page|
        files["templates/#{page}.liquid"] = theme["template_#{page}"]
      end
      ThemeAssets.read(theme).each { |path, bytes| files["#{ThemeAssets::FOLDER}/#{path}"] = bytes }

      Zip::OutputStream
        .write_buffer do |archive|
          files.each do |name, content|
            archive.put_next_entry(name)
            archive.write(content.to_s)
          end
        end
        .string
    end
  end
end
