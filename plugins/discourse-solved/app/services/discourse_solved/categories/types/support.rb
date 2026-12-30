# frozen_string_literal: true

module DiscourseSolved
  module Categories
    module Types
      class Support < ::Categories::Types::Base
        type_id :support

        DEFAULT_AUTO_CLOSE_HOURS = 48

        class << self
          def enable_plugin
            SiteSetting.solved_enabled = true
          end

          def plugin_enabled?
            SiteSetting.solved_enabled
          end

          def category_matches?(category)
            category.enable_accepted_answers?
          end

          def find_matches
            Category.joins(:solved_category_setting).where(
              discourse_solved_category_settings: {
                enable_accepted_answers: true,
              },
            )
          end

          def read_category_settings(category)
            setting = category.solved_setting
            {
              solved_topics_auto_close_hours: setting.auto_close_hours,
              notify_on_staff_accept_solved: setting.notify_on_staff_accept_solved,
              empty_box_on_unsolved: setting.empty_box_on_unsolved,
              shared_issues_enabled: setting.shared_issues_enabled,
            }
          end

          def configure_category(category, guardian:, configuration_values: {})
            values = normalize_configuration_values(configuration_values)
            setting = category.solved_category_setting
            setting = category.build_solved_category_setting if setting.nil? || setting.destroyed?
            already_configured = setting.persisted? && setting.enable_accepted_answers?

            # Newly configured Support categories receive schema defaults for
            # fields present in configuration_schema[:category_settings]; fields
            # omitted from the schema (e.g., empty_box_on_unsolved under Horizon)
            # keep their model defaults or stored values.
            setting.enable_accepted_answers = true

            configuration_schema[:category_settings].each do |field_name, config|
              case field_name
              when :solved_topics_auto_close_hours
                raw =
                  values.fetch(:solved_topics_auto_close_hours) do
                    already_configured ? setting.auto_close_hours : config[:default]
                  end
                setting.auto_close_hours = raw.to_i.clamp(0, DiscourseSolved::MAX_AUTO_CLOSE_HOURS)
              when :notify_on_staff_accept_solved
                raw =
                  values.fetch(:notify_on_staff_accept_solved) do
                    already_configured ? setting.notify_on_staff_accept_solved : config[:default]
                  end
                setting.notify_on_staff_accept_solved = cast_boolean(raw)
              when :empty_box_on_unsolved
                raw =
                  values.fetch(:empty_box_on_unsolved) do
                    already_configured ? setting.empty_box_on_unsolved : config[:default]
                  end
                setting.empty_box_on_unsolved = cast_boolean(raw)
              when :shared_issues_enabled
                raw =
                  values.fetch(:shared_issues_enabled) do
                    already_configured ? setting.shared_issues_enabled : config[:default]
                  end
                setting.shared_issues_enabled = cast_boolean(raw)
              end
            end

            setting.save! if setting.has_changes_to_save?
          end

          def unconfigure_category(category, guardian:)
            setting = category.solved_category_setting
            return if setting.nil? || !setting.enable_accepted_answers?

            setting.update!(enable_accepted_answers: false)
          end

          def configuration_schema
            schema = {
              general_category_settings: {
                name: {
                  default: I18n.t("category_types.support.name"),
                  type: :string,
                },
                style_type: {
                  default: "emoji",
                  type: :string,
                },
                emoji: {
                  default: "red_question_mark",
                  type: :string,
                },
              },
              site_settings: {
                show_filter_by_solved_status: true,
                prioritize_solved_topics_in_search: false,
                show_who_marked_solved: false,
              },
              category_settings: {
                solved_topics_auto_close_hours: {
                  default: DEFAULT_AUTO_CLOSE_HOURS,
                  type: :integer,
                  subtype: :duration,
                  label:
                    I18n.t(
                      "discourse_solved.category_type.solved_topics_auto_close_duration.label",
                    ),
                  description:
                    I18n.t(
                      "discourse_solved.category_type.solved_topics_auto_close_duration.description",
                    ),
                },
                notify_on_staff_accept_solved: {
                  default: true,
                  type: :bool,
                  label:
                    I18n.t("discourse_solved.category_type.notify_on_staff_accept_solved.label"),
                },
              },
              site_texts: {
              },
            }

            # The empty-box-on-unsolved styling isn't used by the Horizon theme,
            # so hide the toggle (and the field) when Horizon is the site's
            # default theme.
            unless default_theme_horizon?
              schema[:category_settings][:empty_box_on_unsolved] = {
                default: true,
                type: :bool,
                label: I18n.t("discourse_solved.category_type.empty_box_on_unsolved.label"),
              }
            end

            if SiteSetting.enable_solved_shared_issues
              schema[:category_settings][:shared_issues_enabled] = {
                default: true,
                type: :bool,
                label: I18n.t("discourse_solved.category_type.enable_shared_issues.label"),
                description:
                  I18n.t("discourse_solved.category_type.enable_shared_issues.description"),
              }

              schema[:site_texts]["js.solved.shared_issue.label"] = {
                label: I18n.t("discourse_solved.category_type.shared_issue_label.label"),
                description:
                  I18n.t("discourse_solved.category_type.shared_issue_label.description"),
                depends_on: "shared_issues_enabled",
              }
            end

            schema
          end

          def icon
            "person_raising_hand"
          end

          def svg_icon
            "circle-question"
          end

          private

          def default_theme_horizon?
            SiteSetting.default_theme_id == Theme::CORE_THEMES["horizon"]
          end

          def normalize_configuration_values(configuration_values)
            return {} if configuration_values.blank?
            return configuration_values if configuration_values.is_a?(ActionController::Parameters)

            configuration_values.with_indifferent_access
          end

          def cast_boolean(value)
            ActiveModel::Type::Boolean.new.cast(value) == true
          end
        end
      end
    end
  end
end
