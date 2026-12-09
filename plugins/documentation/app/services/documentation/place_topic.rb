# frozen_string_literal: true

module Documentation
  # Changes which sidebar section a topic is in when an admin edits its first post in the
  # composer. It can move the topic's link to another section, put it in a brand new section,
  # or take it out of the sidebar altogether with "No section". `from_section_id` is the section
  # the composer showed when the edit started, so if someone else moved the link in the
  # meantime we fail instead of quietly overwriting their change.
  #
  # The topic and `destination_category_id` come straight from EditTopicPlacement, which already holds the
  # topic lock, and core moves the topic into that category in the same transaction.
  class PlaceTopic
    include Service::Base

    params do
      attribute :category_id, :integer
      attribute :from_section_id
      attribute :section_id
      attribute :new_section

      validates :category_id, presence: true
      validates :from_section_id, :section_id, format: { with: /\A[1-9]\d*\z/ }, allow_blank: true
      validate { errors.add(:section_id, :invalid) if section_id.present? && new_section.present? }
    end

    transaction do
      model :category
      policy :can_edit_index, class_name: Policy::CanEditIndex
      policy :visual_index_active, class_name: Policy::VisualIndexActive
      policy :topic_moves_into_category
      policy :topic_visible_in_sidebar
      model :section, optional: true
      policy :requested_section_exists
      only_if(:new_section_requested) { step :find_or_create_root_section }
      model :topic_section_ids, optional: true
      model :source_link, optional: true
      only_if(:placement_changes) do
        policy :placement_is_current
        only_if(:moving_into_section) do
          policy :section_has_room, class_name: Policy::SectionHasRoom
          step :place_link_in_section
        end
        only_if(:leaving_previous_section) { step :remove_source_link }
      end
    end

    only_if(:placement_changes) { step :publish_changes }

    private

    def fetch_category(params:)
      ::Category.lock.find_by(id: params.category_id)
    end

    # The category definition topic can't move out of its own category.
    def topic_moves_into_category(topic:, category:, destination_category_id:)
      destination_category_id == category.id &&
        (topic.category_id == category.id || !topic.is_category_topic?)
    end

    def topic_visible_in_sidebar(topic:, guardian:)
      TopicEligibility.visible_topics(topic.category_id, guardian).exists?(id: topic.id)
    end

    def fetch_section(category:, params:)
      category.doc_categories_index.sidebar_sections.find_by(id: params.section_id.presence)
    end

    def requested_section_exists(section:, params:)
      params.section_id.blank? || section.present?
    end

    def new_section_requested(params:)
      params.new_section.present?
    end

    # This sets the section through the context because only a plain step can pass on
    # FindOrCreateSection's error messages with fail!.
    def find_or_create_root_section(category:, guardian:, params:)
      FindOrCreateSection.call(
        params: {
          category_id: category.id,
          title: params.new_section,
        },
        guardian:,
      ) do
        on_success { |section:| context[:section] = section }
        on_failed_contract { |contract| fail!(contract.errors.full_messages.join(" ")) }
        on_failed_policy(:section_has_room) { |policy| fail!(policy.reason) }
        on_failed_policy(:sidebar_has_room) { |policy| fail!(policy.reason) }
        on_failure { fail!(I18n.t("documentation.errors.index_editor_unavailable")) }
      end
    end

    # Where the topic was before we change anything. The conditions below are checked again
    # after the writes, so they can't look at link records the writes have just moved.
    def fetch_topic_section_ids(category:, topic:)
      category.doc_categories_index.links_targeting(topic).pluck(:sidebar_section_id)
    end

    def fetch_source_link(category:, topic:, params:)
      category
        .doc_categories_index
        .links_targeting(topic)
        .find_by(sidebar_section_id: params.from_section_id.presence)
    end

    # Nothing changes when the topic is already where it was asked to go, or when "No section"
    # was asked for and it isn't in the sidebar. A link in the requested section still counts
    # as a change if the composer also had it somewhere else, since that copy gets removed.
    def placement_changes(topic_section_ids:, section:, source_link:, params:)
      if section.nil?
        topic_section_ids.any?
      else
        topic_section_ids.exclude?(section.id) ||
          (source_link.present? && params.from_section_id.to_i != section.id)
      end
    end

    def placement_is_current(topic_section_ids:, source_link:, params:)
      source_link.present? || (params.from_section_id.blank? && topic_section_ids.empty?)
    end

    def moving_into_section(topic_section_ids:, section:)
      section.present? && topic_section_ids.exclude?(section.id)
    end

    def leaving_previous_section(topic_section_ids:, section:)
      !moving_into_section(topic_section_ids:, section:)
    end

    def place_link_in_section(section:, source_link:, topic:)
      section.place_topic!(topic, link: source_link)
    end

    def remove_source_link(source_link:)
      source_link.destroy!
    end

    def publish_changes(category:)
      Action::PublishSidebarChanges.call(category_ids: [category.id])
    end
  end
end
