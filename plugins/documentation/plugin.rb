# frozen_string_literal: true

# name: documentation
# about: Provides the ability for particular categories to be set aside for documentation, enabling additional features for them.
# meta_topic_id: 322376
# version: 0.0.1
# authors: Discourse
# url: https://github.com/discourse/discourse/tree/main/plugins/documentation

enabled_site_setting :doc_categories_enabled

register_asset "stylesheets/common.scss"

GlobalSetting.add_default :docs_path, "docs"

register_svg_icon "eraser"
register_svg_icon "check-double"
register_svg_icon "arrow-turn-up"
register_svg_icon "book"

module ::DocCategories
  PLUGIN_NAME = "documentation"

  def self.legacy_mode?
    # disable the compatibility mode if the docs plugin is enabled
    return false if defined?(::Docs) && SiteSetting.docs_enabled
    SiteSetting.doc_categories_docs_legacy_enabled
  end

  class Initializer
    attr_reader :plugin

    def initialize(plugin)
      @plugin = plugin
    end

    def apply
      # this method should be overridden by subclasses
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

require_relative "lib/doc_categories/engine"

after_initialize do
  # legacy docs
  add_to_serializer(
    :site,
    :docs_legacy_path,
    include_condition: -> { DocCategories.legacy_mode? },
  ) { GlobalSetting.docs_path }

  documentation_field = DocCategories::Categories::Types::Documentation::CUSTOM_FIELD
  register_category_custom_field_type(documentation_field, :boolean)
  register_preloaded_category_custom_fields(documentation_field)

  reloadable_patch do
    Category.prepend ::DocCategories::Initializers::CategoryExtension
    CategoriesController.prepend ::DocCategories::Initializers::AddCategoryExtensions::CategoryUpdatePermissions
    register_category_type(DocCategories::Categories::Types::Documentation)
  end

  DocCategories::Initializers.apply(self)

  # this plugin uses a plugin initializer pattern to (hopefully) better organize plugin API calls
  # instead of having them all in one file.
  #
  # PLEASE add the plugin code into a separate file in the lib/doc_categories/initializers folder, where
  # they can be organized by theme or feature.
  #
  # To create the plugin initializer file, you should follow the pattern below:
  #
  # module ::DocCategories
  #   module Initializers
  #     class SampleInitializer < Initializer
  #       def apply
  #         # use plugin.add_to_class, plugin.add_to_serializer, etc. here
  #         # eg. plugin.add_to_serializer(...)
  #       end
  #     end
  #   end
  # end
end
