# frozen_string_literal: true

module Live
  class RoomHashtagDataSource
    def self.enabled?
      SiteSetting.live_enabled
    end

    def self.icon
      "microphone-lines"
    end

    def self.type
      "room"
    end

    def self.room_to_hashtag_item(room)
      HashtagAutocompleteService::HashtagItem.new.tap do |item|
        item.text = room.name
        item.description = room.description
        item.slug = room.slug
        item.icon = room.stage? ? "podcast" : icon
        item.style_type = "icon"
        item.relative_url = "#{Discourse.base_path}/live/r/#{room.slug}"
        item.type = type
        item.id = room.id
      end
    end

    def self.find_by_ids(guardian, ids)
      visible_rooms(guardian, Live::Room.where(id: ids)).map { |room| room_to_hashtag_item(room) }
    end

    def self.visible_ids_for_group_sets(ids:, group_id_sets:)
      return [] if ids.blank? || !SiteSetting.live_enabled?

      allowed_group_ids = SiteSetting.live_allowed_groups_map
      all_can_access =
        group_id_sets.all? do |group_ids|
          HashtagAudience.group_set_matches?(group_ids:, allowed_group_ids:)
        end

      return [] if !all_can_access && !Guardian.new.live_public_access?

      scope = Live::Room.persistent.where(id: ids)
      all_staff =
        all_can_access &&
          group_id_sets.all? { |group_ids| group_ids.include?(Group::AUTO_GROUPS[:staff]) }
      scope = scope.public_rooms if !all_staff
      scope.pluck(:id)
    end

    def self.lookup(guardian, slugs)
      return [] if slugs.blank?

      visible_rooms(
        guardian,
        Live::Room.where("LOWER(slug) IN (?)", slugs.map(&:downcase)),
      ).map { |room| room_to_hashtag_item(room) }
    end

    def self.search(
      guardian,
      term,
      limit,
      condition = HashtagAutocompleteService.search_conditions[:contains]
    )
      escaped_term = ActiveRecord::Base.sanitize_sql_like(term)
      pattern =
        if condition == HashtagAutocompleteService.search_conditions[:starts_with]
          "#{escaped_term}%"
        else
          "%#{escaped_term}%"
        end

      visible_rooms(
        guardian,
        Live::Room.where("slug ILIKE :pattern OR name ILIKE :pattern", pattern: pattern),
      ).take(limit).map { |room| room_to_hashtag_item(room) }
    end

    def self.search_sort(search_results, _term)
      search_results.sort_by { |result| result.text.downcase }
    end

    def self.search_without_term(guardian, limit)
      visible_rooms(guardian, Live::Room.all).take(limit).map { |room| room_to_hashtag_item(room) }
    end

    def self.visible_rooms(guardian, scope)
      scope
        .merge(Live::Room.visible_to(guardian))
        .includes(:room_memberships)
        .order(:name)
        .select { |room| guardian.can_see_live_room?(room) }
    end
    private_class_method :visible_rooms
  end
end
