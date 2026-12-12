# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListSiteSettings < SiteAdministrationReadTool
        def self.name
          "discourse_list_site_settings"
        end

        def self.translation_key
          "list_site_settings"
        end

        def self.signature
          signature_from_schema(
            description:
              "List visible site settings and their values. Sensitive values are hidden.",
            input_schema: DiscourseMcp::Tools::ListSiteSettings::INPUT_SCHEMA,
          )
        end

        def invoke
          read_as_admin do |guardian, args|
            offset = args.fetch("offset", 0)
            limit = args.fetch("limit", 100)
            result =
              SiteSettingAdministration.list(
                guardian:,
                offset:,
                limit:,
                **args.slice("categories", "plugin", "names", "overridden_only").symbolize_keys,
              )
            {
              site_settings:
                result.definitions.map do |setting|
                  secret = SiteSettingAdministration.blocked?(setting)
                  {
                    setting: setting[:setting].to_s,
                    type: setting[:type].to_s,
                    value: (setting[:value] unless secret),
                    default: (setting[:default] unless secret),
                    secret:,
                    overridden: SiteSettingAdministration.overridden?(setting),
                    requires_confirmation: setting[:requires_confirmation].present?,
                    editable_by_this_tool:
                      !secret && !SiteSettingAdministration.unsupported_type?(setting),
                  }
                end,
              meta: {
                offset:,
                limit:,
                returned: result.definitions.length,
                total: result.total,
                has_more: result.has_more,
                next_offset: (offset + result.definitions.length if result.has_more),
              },
            }
          end
        end
      end
    end
  end
end
