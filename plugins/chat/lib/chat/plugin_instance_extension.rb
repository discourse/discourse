# frozen_string_literal: true

module Chat
  module PluginInstanceExtension
    def self.prepended(base)
      DiscoursePluginRegistry.define_register(:chat_markdown_features, Set)
    end

    def chat
      ChatPluginApiExtensions
    end

    module ChatPluginApiExtensions
      def self.enable_markdown_feature(name)
        DiscoursePluginRegistry.chat_markdown_features << name
        # the client's list is built before later plugins register theirs
        Site.markdown_additional_options.dig("chat", :limited_pretty_text_features)&.push(name.to_s)
      end
    end
  end
end
