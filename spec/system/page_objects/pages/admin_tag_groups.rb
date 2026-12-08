# frozen_string_literal: true

module PageObjects
  module Pages
    class AdminTagGroups < PageObjects::Pages::Base
      TAGS_CHOOSERS = ".group-tags-list .tag-chooser, .group-tags-list .d-select-tag"

      def tags_chooser
        tag_chooser(".group-tags-list")
      end

      def parent_tag_chooser
        tag_chooser(".parent-tag-section")
      end

      def has_tag_group_in_sidebar?(name)
        has_css?(".tag-groups-sidebar li", text: name)
      end

      def has_no_tag_group_in_sidebar?(name)
        has_no_css?(".tag-groups-sidebar li", text: name)
      end

      def has_tags_label?
        has_css?(".group-tags-list label", text: I18n.t("js.tagging.groups.tags_label"))
      end

      def has_parent_tag_label?
        has_css?(".parent-tag-section label", text: I18n.t("js.tagging.groups.parent_tag_label"))
      end

      def has_visible_permission_label?
        has_css?(
          "label[for='visible-permission']",
          text: I18n.t("js.tagging.groups.usable_only_by_groups"),
        )
      end

      def has_name?(name)
        within(".group-name") { page.has_field?(with: name) }
      end

      def has_tag_in_group?(tag_name)
        has_css?(TAGS_CHOOSERS, text: tag_name)
      end

      def has_no_tag_in_group?(tag_name)
        has_no_css?(TAGS_CHOOSERS, text: tag_name)
      end

      def visit
        page.visit("/tag_groups")
        self
      end

      def visit_tag_group(tag_group)
        page.visit("/tag_groups/#{tag_group.id}")
        self
      end

      def click_new_tag_group
        if has_css?(".tag-groups-sidebar .btn-default", wait: 0)
          find(".tag-groups-sidebar .btn-default").click
        else
          find(".tag-group-content .btn-primary").click
        end
        self
      end

      def fill_name(name)
        find(".group-name input").fill_in(with: name)
        self
      end

      def select_public_permission
        find("#public-permission").click
        self
      end

      def select_visible_permission
        find("#visible-permission").click
        self
      end

      def has_visible_permission_checked?
        find("#visible-permission").checked?
      end

      def has_private_permission_checked?
        find("#private-permission").checked?
      end

      def has_public_permission_checked?
        find("#public-permission").checked?
      end

      def has_private_group?(group_name)
        has_css?(
          ".group-visibility-option:has(#private-permission) .group-chooser",
          text: group_name,
        )
      end

      def private_group_chooser
        PageObjects::Components::SelectKit.new(
          ".group-visibility-option:has(#private-permission) .group-chooser",
        )
      end

      def save
        find(".tag-group-controls .btn-primary").click
        self
      end

      def click_delete
        find(".tag-group-controls .btn-danger").click
        PageObjects::Components::Dialog.new
      end

      def click_tag_group(name)
        find(".tag-groups-sidebar li a", text: name).click
        self
      end

      private

      # A DSelect driver when the new select controls render the chooser, a select-kit one
      # otherwise.
      def tag_chooser(container)
        legacy_selector = "#{container} .tag-chooser"
        selector = "#{container} .d-select-tag"
        if has_css?("#{legacy_selector}, #{selector}") && has_css?(selector, wait: 0)
          PageObjects::Components::UiKit::DSelect.at(selector)
        else
          PageObjects::Components::SelectKit.new(legacy_selector)
        end
      end
    end
  end
end
