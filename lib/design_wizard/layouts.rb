# frozen_string_literal: true

module DesignWizard
  # Pre-made homepage layouts plugins offer in the wizard. Core only lists,
  # previews and hands them back: what a layout is and how it gets installed on
  # a theme belongs to the plugin offering it.
  #
  # An option is `{ id:, name:, description:, thumbnail_light_url:,
  # thumbnail_dark_url:, outlet:, layout:, editor_name:, editor_url: }`, where
  # `layout` is the block layout previewed in `outlet` before it is installed.
  class Layouts
    def self.options
      DiscoursePluginRegistry.apply_modifier(:design_wizard_layouts, [])
    end

    # The id of the layout installed on the theme, which may be one the wizard
    # doesn't offer (an admin's own), so a revert can put it back.
    def self.current_id(theme_id)
      DiscoursePluginRegistry.apply_modifier(:design_wizard_current_layout, nil, theme_id:)
    end

    # Whether a plugin can install the layout: an offered one, or one an admin
    # made that a revert may need to put back.
    def self.available?(id)
      options.any? { |option| option[:id] == id } ||
        DiscoursePluginRegistry.apply_modifier(:design_wizard_layout_available, false, id:)
    end

    # Installs the layout on the theme, or removes the installed one when `id`
    # is blank. Returns whether a plugin handled it.
    def self.apply(theme:, id:, guardian:)
      DiscoursePluginRegistry.apply_modifier(
        :design_wizard_apply_layout,
        false,
        theme:,
        id:,
        guardian:,
      )
    end

    # Themes plugins create to hold a layout, which the wizard can replace, so
    # they don't stop it from being offered.
    def self.theme_ids
      DiscoursePluginRegistry.apply_modifier(:design_wizard_layout_theme_ids, [])
    end
  end
end
