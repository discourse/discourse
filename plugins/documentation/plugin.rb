# frozen_string_literal: true

# name: documentation
# about: Provides the ability for particular categories to be set aside for documentation, enabling additional features for them.
# meta_topic_id: 322376
# version: 0.0.1
# authors: Discourse
# url: https://github.com/discourse/discourse/tree/main/plugins/documentation

enabled_site_setting :documentation_enabled

load_assets_when_disabled do |request|
  Documentation::Categories::Types::Documentation.visible? && AdminConstraint.new.matches?(request)
end

register_asset "stylesheets/common.scss"

GlobalSetting.add_default :docs_path, "docs"

register_svg_icon "eraser"
register_svg_icon "check-double"
register_svg_icon "arrow-turn-up"
register_svg_icon "book"

module ::Documentation
  PLUGIN_NAME = "documentation"

  def self.legacy_mode?
    return false if defined?(::Docs) && SiteSetting.docs_enabled
    SiteSetting.documentation_docs_legacy_enabled
  end

  class Initializer
    attr_reader :plugin

    def initialize(plugin)
      @plugin = plugin
    end

    def apply
      raise NotImplementedError
    end
  end

  module Initializers
    module_function

    def apply(plugin)
      constants.each do |c|
        klass = const_get(c)
        klass.new(plugin).apply if klass.is_a?(Class) && klass < Initializer
      end
    end
  end
end

require_relative "lib/documentation/engine"

after_initialize do
  add_to_serializer(
    :site,
    :docs_legacy_path,
    include_condition: -> { Documentation.legacy_mode? },
  ) { GlobalSetting.docs_path }

  documentation_field = Documentation::Categories::Types::Documentation::CUSTOM_FIELD
  simple_mode_field = Documentation::Categories::Types::Documentation::SIMPLE_MODE_FIELD
  register_category_custom_field_type(documentation_field, :boolean)
  register_preloaded_category_custom_fields(documentation_field)
  register_category_custom_field_type(simple_mode_field, :boolean)
  register_preloaded_category_custom_fields(simple_mode_field)

  reloadable_patch do
    Topic.prepend ::Documentation::Initializers::PlaceNewTopic::TopicPlacement
    PostsController.prepend ::Documentation::EditTopicPlacement
    Category.prepend ::Documentation::Initializers::CategoryExtension
    CategoriesController.prepend ::Documentation::Initializers::AddCategoryExtensions::CategoryUpdatePermissions
    register_category_type(Documentation::Categories::Types::Documentation)
  end

  Documentation::Initializers.apply(self)
end
