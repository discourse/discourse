# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      # Installs a theme from core's list of popular themes, once an
      # administrator approves it, without making it live, so it can be
      # previewed first. It's saved as an appearance change, so
      # activate_appearance_change makes it live and revert_appearance_change
      # switches back. It also switches the site to a theme it already has,
      # such as Horizon, by id, which is never installed again.
      class InstallPopularTheme < AppearanceChangeTool
        # one for each of AppearanceChange::InstallTheme::CORE_THEMES, and
        # Concord, which the site can switch to by id
        CORE_THEME_DESCRIPTIONS = {
          "foundation" => "Discourse's classic default theme.",
          "horizon" => "Discourse's modern theme, with a choice of color palettes.",
          "concord" =>
            "Discourse's chat-first theme, with a single list of categories, chat channels and voice rooms.",
        }.freeze

        def self.name
          "install_popular_theme"
        end

        def self.signature
          themes =
            PopularThemes
              .themes
              .map { |entry| "- #{entry[:id]}: #{entry[:name]}. #{entry[:description]}" }
              .join("\n")
          core_themes =
            AppearanceChange::InstallTheme::CORE_THEMES
              .keys
              .map { |id| "- #{id}: #{id.capitalize}. #{CORE_THEME_DESCRIPTIONS.fetch(id)}" }
              .join("\n")

          {
            name:,
            description: <<~DESCRIPTION.strip,
              Requests approval to switch to a theme the site already has, or to install a ready-made theme maintained by Discourse, without making it live, so the administrator can preview it. Use it when they want a different design rather than new colors or styles, or ask what themes they could use. Each one brings its own layout and palettes. Pass theme_id for a theme the site has, as listed in the appearance options, or theme for one of these. Ready-made themes:
              #{themes}
              Core themes, which the site already has and are never installed:
              #{core_themes}
            DESCRIPTION
            parameters: [
              {
                name: "theme",
                type: "string",
                enum:
                  PopularThemes.themes.map { |entry| entry[:id] } +
                    AppearanceChange::InstallTheme::CORE_THEMES.keys,
                description: "The ready-made or core theme to use, when theme_id isn't given",
              },
              {
                name: "theme_id",
                type: "integer",
                description: "The id of a theme the site already has, from the appearance options",
              },
            ],
          }
        end

        def self.custom_system_message
          <<~TEXT
            To list themes, or to pass theme_id, you need the appearance options. If they are not in your instructions and generate_appearance_change can be loaded with tool_discovery, load it first. A core or ready-made theme can be passed as theme without them. When an administrator wants a different design rather than new colors or styles, or asks which themes they could use, offer the themes the appearance options list, using their names and never their ids, and suggest the ones that fit. Only call install_popular_theme once they've chosen one, or when they name a theme themselves. Pass theme_id for a theme the site has; it's never installed again. Installing or saving needs approval and doesn't change the site. Once it's saved, share the preview link and ask whether to make it live with activate_appearance_change, using the returned appearance_change_id. Its layout and palettes replace the current theme's.
          TEXT
        end

        def parameters_for_approval
          parameters.merge(approved_target: installed_theme&.id&.to_s || "install")
        end

        def approval_title
          return I18n.t("discourse_ai.appearance_authoring.not_popular") if !known_theme?

          I18n.t(
            "discourse_ai.ai_bot.chat_tool_approval.#{approval_key}_title",
            name: installed_theme&.name || popular_theme[:name],
          )
        end

        def approval_changes
          []
        end

        def approval_details
          return I18n.t("discourse_ai.appearance_authoring.not_popular") if !known_theme?

          I18n.t(
            "discourse_ai.ai_bot.chat_tool_approval.#{approval_key}_details",
            description: popular_theme&.dig(:description),
            remote_url: popular_theme&.dig(:remote_url),
            name: installed_theme&.name,
          )
        end

        def approval_question
          I18n.t("discourse_ai.ai_bot.chat_tool_approval.#{approval_key}_question")
        end

        def validation_error
          if !known_theme?
            refusal = AppearanceAuthoring.denial(user: context.user, phase: execution_phase)
            return error_response(refusal) if refusal
            key = site_theme_id ? "theme_not_found" : "not_popular"
            return error_response(I18n.t("discourse_ai.appearance_authoring.#{key}"))
          end
          # a theme the site already has isn't a new one
          refusal =
            AppearanceAuthoring.denial(
              user: context.user,
              phase: execution_phase,
              new_theme: installed_theme.nil?,
            )
          return error_response(refusal) if refusal
          if installed_theme&.default?
            return(
              error_response(
                I18n.t(
                  "discourse_ai.appearance_authoring.already_default",
                  name: installed_theme.name,
                ),
              )
            )
          end
          if installed_theme && !context.user.guardian.can_edit_theme?(installed_theme)
            key = site_theme_id ? "theme_not_selectable" : "theme_not_editable"
            return error_response(I18n.t("discourse_ai.appearance_authoring.#{key}"))
          end

          nil
        end

        def invoke
          if (error = validation_error)
            return error
          end

          with_approval do |reviewable|
            approved_target = reviewable.target.tool_parameters.fetch("approved_target")
            result =
              AppearanceChange::InstallTheme.call(
                params: {
                  remote_url: (popular_theme&.dig(:remote_url) if !site_theme_id),
                  core_theme: (theme_key if core_theme?),
                  theme_id: site_theme_id,
                  approved_target:,
                },
                guardian: context.user.guardian,
              )
            next failure_response(result) if result.failure?

            appearance_change = result[:appearance_change]
            {
              status: "success",
              appearance_change_id: appearance_change.id,
              name: appearance_change.name,
              preview_url: AppearanceAuthoring.preview_url(appearance_change),
              message:
                I18n.t(
                  "discourse_ai.appearance_authoring.#{approved_target == "install" ? "installed" : "saved_existing_theme"}",
                ),
            }
          end
        rescue ActiveRecord::ActiveRecordError
          error_response(I18n.t("discourse_ai.appearance_authoring.failed"))
        end

        private

        # theme_id takes the place of theme when both are given
        def theme_key
          site_theme_id ? "" : parameters[:theme].to_s
        end

        def site_theme_id
          id = parameters[:theme_id]
          id.to_i if id.present? && id.to_s.match?(/\A-?\d+\z/)
        end

        def core_theme?
          AppearanceChange::InstallTheme::CORE_THEMES.key?(theme_key)
        end

        # a popular theme, or a theme the site has
        def known_theme?
          popular_theme.present? ||
            ((core_theme? || site_theme_id.present?) && installed_theme.present?)
        end

        def popular_theme
          return @popular_theme if defined?(@popular_theme)
          @popular_theme =
            if site_theme_id
              PopularThemes.find_by_remote_url(installed_theme&.remote_theme&.remote_url)
            else
              PopularThemes.themes.find { |entry| entry[:id] == theme_key }
            end
        end

        # The site's copy of the theme, when it already has one.
        def installed_theme
          return @installed_theme if defined?(@installed_theme)
          if site_theme_id
            return @installed_theme = Theme.find_by(id: site_theme_id, component: false)
          end
          if core_theme?
            return(
              @installed_theme =
                Theme.find_by(
                  id: AppearanceChange::InstallTheme::CORE_THEMES.fetch(theme_key),
                  component: false,
                )
            )
          end
          return if popular_theme.nil?
          url = popular_theme[:remote_url].downcase
          @installed_theme =
            Theme
              .where(component: false)
              .joins(:remote_theme)
              .where("lower(remote_themes.remote_url) IN (?)", [url, "#{url}.git"])
              .order(:id)
              .first
        end

        def approval_key
          installed_theme ? "use_theme" : "install_theme"
        end

        def approved_parameters?(tool_parameters)
          known_theme? && tool_parameters["theme"].to_s == parameters[:theme].to_s &&
            tool_parameters["theme_id"].to_s == parameters[:theme_id].to_s &&
            tool_parameters["approved_target"].present?
        end
      end
    end
  end
end
