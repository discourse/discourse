# frozen_string_literal: true

module TestImpact
  # Scan in each checkout, before the jobs discard their official plugins.
  # An optional integration may never execute in the recorded suite.
  class PluginDependencies
    REFERENCE =
      %r{(?:plugins/|requires_plugin\s+["'])([\w-]+)|\b(\w+)(?=::)|\b(?:SiteSetting|siteSettings)\.(\w+)}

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
      lookups = Hash.new { |hash, name| hash[name] = Set.new }
      backend = Hash.new { |hash, name| hash[name] = Set.new }
      browser = Hash.new { |hash, name| hash[name] = Set.new }
      plugins.each do |path|
        directory = File.dirname(path)
        name = File.basename(directory)
        pattern =
          "#{directory}/{plugin.rb,{app,lib,assets,admin,config,spec,test}/**/*.{rb,js,gjs,ts,gts,scss,css,sass}}"
        Dir.glob(pattern, base: root) do |file|
          next if file.include?("/vendor/") || file.include?("/node_modules/")
          source = File.read(File.join(root, file))
          if file.end_with?(".rb") && source.include?("# test-impact: registry lookup")
            source.scan(/^[ \t]*# test-impact: registry lookup\n[ \t]*def /) do
              lookups[name] << [file, Regexp.last_match.pre_match.count("\n") + 2]
            end
          end
          references = Set.new
          source.scan(REFERENCE) do |plugin, namespace, setting|
            provider = plugin || providers[namespace || setting]
            next if !provider || provider == name
            references << provider
            # Only Ruby coverage uses the same line numbers as the source.
            line = file.end_with?(".rb") ? Regexp.last_match.pre_match.count("\n") + 1 : 0
            backend[provider] << [file, line]
          end
          references.each do |provider|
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
        "registry_lookups" => lookups.transform_values { |methods| methods.to_a.sort },
        "backend_references" => backend.transform_values { |files| files.to_a.sort },
        "browser_references" => browser.transform_values { |files| files.to_a.sort },
      }
    end
  end
end
