# frozen_string_literal: true

module TestImpact
  # Scan in each checkout, before the jobs discard their official plugins.
  # An optional integration may never execute in the recorded suite.
  class PluginDependencies
    def self.scan(root)
      providers = {}
      plugins = Dir.glob("plugins/*/plugin.rb", base: root)
      plugins.each do |path|
        name = path.split("/")[1]
        source = File.read(File.join(root, path))
        source.scan(/^module (?:::)?(\w+)\s*$|^enabled_site_setting :(\w+)/) do |namespace, setting|
          providers[namespace || setting] = name
        end
      end

      consumers = Hash.new { |hash, name| hash[name] = Set.new }
      browser = Hash.new { |hash, name| hash[name] = Set.new }
      plugins.each do |path|
        directory = File.dirname(path)
        name = File.basename(directory)
        pattern =
          "#{directory}/{plugin.rb,{app,lib,assets,admin,config,spec,test}/**/*.{rb,js,gjs,ts,gts,scss,css,sass}}"
        Dir.glob(pattern, base: root) do |file|
          next if file.include?("/vendor/") || file.include?("/node_modules/")
          source = File.read(File.join(root, file))
          references = source.scan(%r{(?:plugins/|requires_plugin\s+["'])([\w-]+)}).flatten
          source.scan(/\b(\w+)(?=::)|\b(?:SiteSetting|siteSettings)\.(\w+)/) do |namespace, setting|
            provider = providers[namespace || setting]
            references << provider if provider
          end
          references.uniq.each do |provider|
            next if provider == name
            consumers[provider] << name
            if !file.end_with?(".rb") || file.include?("/spec/system/")
              # A setting or an endpoint can affect its caller without
              # making every consumer of that caller depend on the provider.
              imported =
                source.include?("discourse/plugins/#{provider}/") ||
                  file.end_with?(".scss", ".css", ".sass")
              browser[provider] << [file, imported ? "import" : "reference"]
            end
          end
        end
      end
      {
        "plugin_consumers" => consumers.transform_values { |names| names.to_a.sort },
        "browser_references" => browser.transform_values { |files| files.to_a.sort },
      }
    end
  end
end
