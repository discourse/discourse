# frozen_string_literal: true

# Used as a data source via HashtagAutocompleteService to provide tag
# results when looking up a tag slug via markdown or searching for
# tags via the # autocomplete character.
class TagHashtagDataSource
  def self.enabled?
    SiteSetting.tagging_enabled
  end

  def self.icon
    "tag"
  end

  def self.type
    "tag"
  end

  def self.style_type
    "icon"
  end

  def self.ref_for(tag_id)
    Tag.where(id: tag_id).pick(:name)
  end

  def self.tag_to_hashtag_item(tag, guardian)
    topic_count_column = Tag.topic_count_column(guardian)

    tag =
      Tag.new(
        tag.slice(:id, :name, :slug, :description).merge(topic_count_column => tag[:count]),
      ) if tag.is_a?(Hash)

    HashtagAutocompleteService::HashtagItem.new.tap do |item|
      item.text = tag.name
      item.secondary_text = "x#{tag.public_send(topic_count_column)}"
      item.description = tag.description
      item.slug = tag.name
      item.relative_url = tag.url
      item.icon = icon
      item.style_type = style_type
      item.id = tag.id
    end
  end
  private_class_method :tag_to_hashtag_item

  def self.find_by_ids(guardian, ids)
    DiscourseTagging
      .filter_visible(Tag.where(id: ids), guardian)
      .map { |tag| tag_to_hashtag_item(tag, guardian) }
  end

  def self.visible_ids_for_group_sets(ids:, group_id_sets:)
    return [] if ids.blank?

    scope = Tag.where(id: ids)
    group_id_sets.each do |group_ids|
      permitted =
        DiscourseTagging.visible_tags_for_groups(
          group_ids: (group_ids + [Group::AUTO_GROUPS[:everyone]]).uniq,
          category_ids: Category.readable_by_groups(group_ids).select(:id),
        )
      scope = scope.where(id: permitted.select(:id))
    end
    scope.pluck(:id)
  end

  def self.lookup(guardian, slugs)
    DiscourseTagging
      .filter_visible(Tag.where_name(slugs), guardian)
      .map { |tag| tag_to_hashtag_item(tag, guardian) }
  end

  def self.search(
    guardian,
    term,
    limit,
    condition = HashtagAutocompleteService.search_conditions[:contains]
  )
    tags_with_counts, _ =
      DiscourseTagging.filter_allowed_tags(
        guardian,
        term: term,
        term_type:
          (
            if condition == HashtagAutocompleteService.search_conditions[:starts_with]
              DiscourseTagging.term_types[:starts_with]
            else
              DiscourseTagging.term_types[:contains]
            end
          ),
        with_context: true,
        limit: limit,
        order_search_results: true,
      )

    tags_with_counts = Tag.with_localizations(tags_with_counts)

    TagsController
      .tag_counts_json(tags_with_counts, guardian)
      .take(limit)
      .map { |tag| tag_to_hashtag_item(tag, guardian) }
  end

  def self.search_sort(search_results, _)
    search_results.sort_by { |item| item.text.downcase }
  end

  def self.search_without_term(guardian, limit)
    tags_with_counts, _ =
      DiscourseTagging.filter_allowed_tags(
        guardian,
        with_context: true,
        limit: limit,
        order_popularity: true,
        excluded_tag_names: DiscourseTagging.muted_tags(guardian.user),
      )

    tags_with_counts = Tag.with_localizations(tags_with_counts)

    TagsController
      .tag_counts_json(tags_with_counts, guardian)
      .take(limit)
      .map { |tag| tag_to_hashtag_item(tag, guardian) }
  end
end
