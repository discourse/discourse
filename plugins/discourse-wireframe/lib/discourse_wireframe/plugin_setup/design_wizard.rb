# frozen_string_literal: true

module DiscourseWireframe
  module PluginSetup
    # Offers the preset homepage layouts in core's design wizard and installs the
    # picked one as a design of the wizard's theme. A design the admin made
    # themselves is reported as `design:<id>`, so a wizard revert can put it back.
    #
    # The keyword-style args at each `apply_modifier` call site arrive as one
    # trailing positional Hash, so the blocks MUST NOT declare keyword parameters.
    module DesignWizard
      DESIGN_PREFIX = "design:"
      IMAGES_PATH = "/plugins/discourse-wireframe/images/design-wizard"
      EDITOR_PATH = "/admin/config/customize/layouts"

      def self.apply(plugin)
        plugin.register_modifier(:design_wizard_layouts) do |options|
          options + DiscourseWireframe::Presets.ids.map { |id| option_for(id) }
        end

        plugin.register_modifier(:design_wizard_current_layout) do |current, opts|
          next current if current

          design_id = DiscourseWireframe::BlockLayoutCompanion.companion_id_for(opts[:theme_id])
          next if design_id.nil?

          preset_id =
            DiscourseWireframe::BlockLayoutCompanion.where(component_theme_id: design_id).pick(
              :preset_id,
            )
          preset_id.presence || "#{DESIGN_PREFIX}#{design_id}"
        end

        plugin.register_modifier(:design_wizard_layout_available) do |available, opts|
          available || design_exists?(opts[:id])
        end

        plugin.register_modifier(:design_wizard_apply_layout) do |handled, opts|
          theme, id, guardian = opts.values_at(:theme, :id, :guardian)

          if id.blank?
            DiscourseWireframe::BlockLayoutCompanion.uninstall_all(theme)
            true
          elsif id.start_with?(DESIGN_PREFIX)
            DiscourseWireframe::BlockLayoutCompanion.install(
              theme,
              id.delete_prefix(DESIGN_PREFIX).to_i,
            )
          elsif DiscourseWireframe::Presets.ids.include?(id)
            installed = DiscourseWireframe::BlockLayoutCompanion.install_preset(theme, id, guardian)
            enable_custom_homepage(theme, guardian) if installed
            installed
          else
            handled
          end
        end

        plugin.register_modifier(:design_wizard_layout_theme_ids) do |ids|
          ids + DiscourseWireframe::BlockLayoutCompanion.pluck(:component_theme_id)
        end
      end

      def self.design_exists?(id)
        id.to_s.start_with?(DESIGN_PREFIX) &&
          DiscourseWireframe::BlockLayoutCompanion.exists?(
            component_theme_id: id.delete_prefix(DESIGN_PREFIX).to_i,
          )
      end

      def self.option_for(id)
        {
          id:,
          name: I18n.t("discourse_wireframe.presets.#{id}.name"),
          description: I18n.t("discourse_wireframe.presets.#{id}.description"),
          thumbnail_light_url: "#{IMAGES_PATH}/#{id}-light.svg",
          thumbnail_dark_url: "#{IMAGES_PATH}/#{id}-dark.svg",
          outlet: DiscourseWireframe::Presets::OUTLET,
          layout: DiscourseWireframe::Presets.layout_document(id)[:layout],
          editor_name: I18n.t("discourse_wireframe.presets.editor_name"),
          editor_url: EDITOR_PATH,
        }
      end

      # A theme that turned its layout homepage off would hide the layout just
      # installed on it.
      def self.enable_custom_homepage(theme, guardian)
        return if SiteSetting.custom_homepage(theme_id: theme.id)

        Themes::ThemeSiteSettingManager.call(
          guardian:,
          params: {
            theme_id: theme.id,
            name: :custom_homepage,
            value: true,
          },
        )
      end
    end
  end
end
