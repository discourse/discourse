# frozen_string_literal: true

module ::Documentation::Reports
  class MissingTopicsReport
    def initialize(report)
      @report = report

      @report.dates_filtering = false
      @report.modes = [:table]
      @report.data = []
    end

    def run
      return unless filters = set_filters
      set_labels(filters)
      set_data(filters)
    end

    private

    def set_filters
      documentation_categories =
        Category.secured(@report.guardian).where(id: Category.doc_category_ids)
      return if documentation_categories.blank?

      doc_category_choices =
        documentation_categories.map { |category| { id: category.id, name: category.name } }
      if doc_category_choices.size > 1
        doc_category_choices.prepend({ id: -1, name: I18n.t("js.category.all") })
      end

      category_id = @report.filters[:doc_category].to_i if @report.filters[:doc_category].present?
      category_id ||= doc_category_choices.first[:id]

      @report.add_filter(
        "doc_category",
        type: "list",
        choices: doc_category_choices,
        default: category_id,
        allow_any: false,
        auto_insert_none_item: false,
      )

      documentation_categories =
        documentation_categories.filter { |category| category.id == category_id } if category_id !=
        -1
      return if documentation_categories.blank?

      include_topic_from_subcategories = false

      if documentation_categories.any? { |category| Category.subcategory_ids(category.id).present? }
        include_topic_from_subcategories = @report.filters[:include_topic_from_subcategories]
        include_topic_from_subcategories =
          !!ActiveRecord::Type::Boolean.new.cast(include_topic_from_subcategories)
        @report.add_filter(
          "include_topic_from_subcategories",
          type: "bool",
          default: include_topic_from_subcategories,
        )
      end

      { categories: documentation_categories, include_topic_from_subcategories: }
    end

    def set_labels(filters)
      @report.labels = [
        {
          type: :topic,
          properties: {
            title: :title,
            id: :id,
          },
          title: I18n.t("reports.doc_categories_missing_topics.labels.topic"),
        },
      ]

      if filters[:categories].size > 1
        @report.labels << {
          type: :link,
          properties: %i[index_category_url index_category_name],
          title: I18n.t("reports.doc_categories_missing_topics.labels.index_category"),
        }
      end
    end

    def set_data(filters)
      filters => { categories:, include_topic_from_subcategories: }

      data = []

      categories.each do |category|
        # Only topic-mode indexes are supported by these reports for now. Direct-mode
        # indexes store their structure in sidebar_links rather than a parseable topic,
        # which would require a different code path. TODO: support direct-mode indexes.
        index_topic_id = category.doc_index_topic_id
        next if index_topic_id.nil? || index_topic_id < 0

        indexed_topic_ids =
          Topic
            .find_by(id: index_topic_id)
            &.yield_self do |index_topic|
              Documentation::DocIndexTopicParser.new(index_topic.first_post&.cooked).sections
            end
            &.flat_map do |section|
              section[:links].filter_map do |link|
                Documentation::Url.extract_topic_id_from_url(link[:href]) if link[:href].present?
              end
            end
            &.uniq
        indexed_topic_ids ||= []

        # existing topics
        topic_query =
          TopicQuery.new(
            Discourse.system_user,
            { limit: false, no_subcategories: !include_topic_from_subcategories },
          )

        existing_topic_ids = topic_query.list_category_topic_ids(category)
        missing_topic_ids = existing_topic_ids - indexed_topic_ids - [index_topic_id]

        data +=
          (@report.guardian || Guardian.new)
            .visible_topic_scope(Topic.where(id: missing_topic_ids, visible: true))
            .pluck(:id, :title)
            .map do |id, title|
              {
                id:,
                title:,
                index_category_id: category.id,
                index_category_name: category.name,
                index_category_url: "/c/#{category.id}",
              }
            end
      end

      @report.data = data
    end
  end
end
