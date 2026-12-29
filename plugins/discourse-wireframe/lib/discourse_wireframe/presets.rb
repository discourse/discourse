# frozen_string_literal: true

module DiscourseWireframe
  # Ready-made homepage layouts offered in the design wizard. Each is built for
  # the site it lands on: categories come from the site rather than the layout,
  # and blocks from plugins that aren't enabled are left out.
  module Presets
    OUTLET = DiscourseWireframe::HomepageLayout::OUTLET
    FEATURED_CATEGORY_COUNT = 3
    IDS = %w[saas].freeze

    # @return [Array<String>] the ids of the presets the site can use.
    def self.ids
      IDS
    end

    # @param id [String]
    # @return [Hash, nil] the preset's block layout document, or nil when unknown.
    def self.layout_document(id)
      return if ids.exclude?(id)
      { schema_version: 1, layout: public_send("#{id}_layout") }
    end

    # Search up front, then featured categories, then recent topics beside a
    # sidebar of upcoming events and top contributors.
    def self.saas_layout
      sidebar = [
        ({ block: "events:upcoming-events", args: { count: 4 } } if events_enabled?),
        { block: "featured-users" },
      ].compact

      [
        {
          block: "layout",
          args: {
            mode: "stack",
          },
          children: [
            {
              block: "section",
              args: {
                padding: "small",
                surface: "transparent",
                backgroundColor: "#d4acfb",
              },
              children: [
                { block: "welcome-banner", args: { textColor: "#000000", headingSize: "x-large" } },
                {
                  block: "section",
                  args: {
                    padding: "small",
                    surface: "subtle",
                  },
                  children: [
                    {
                      block: "featured-categories",
                      args: {
                        categories: featured_category_ids.join("|"),
                        description: true,
                        allCategoriesLabel: I18n.t("discourse_wireframe.presets.view_more"),
                      },
                    },
                  ],
                },
                {
                  block: "layout",
                  args: {
                    mode: "row",
                    gap: 0.5,
                  },
                  children: [
                    {
                      block: "section",
                      args: {
                        padding: "none",
                      },
                      containerArgs: {
                        row: {
                          width: "2/3",
                        },
                      },
                      children: [
                        {
                          block: "recent-topics",
                          args: {
                            title: I18n.t("discourse_wireframe.presets.latest_discussion"),
                            count: 6,
                          },
                        },
                      ],
                    },
                    {
                      block: "section",
                      args: {
                        padding: "none",
                      },
                      containerArgs: {
                        row: {
                          width: "1/3",
                        },
                      },
                      children: sidebar,
                    },
                  ],
                },
              ],
            },
          ],
        },
      ]
    end

    # The site's first public categories in the order admins arranged them.
    def self.featured_category_ids
      Category
        .secured(Guardian.new)
        .where(parent_category_id: nil)
        .where.not(id: SiteSetting.uncategorized_category_id)
        .order(:position, :id)
        .limit(FEATURED_CATEGORY_COUNT)
        .pluck(:id)
    end

    def self.events_enabled?
      !!Discourse.plugins_by_name["discourse-events"]&.enabled?
    end
  end
end
