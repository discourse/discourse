# frozen_string_literal: true

module Chat
  module MessageOneboxes
    MAX_LINKS = 20
    LINK_ATTRIBUTE = "data-internal-chat-link"

    def self.viewer_permissions?
      SiteSetting.login_required || !Chat.anonymous_public_channel_access_allowed?
    end

    def self.placeholder(url, element)
      return if !viewer_permissions? || !message_route(url)

      link = element.dup
      link.remove_class(
        "#{Oneboxer::ONEBOX_CSS_CLASS} #{Oneboxer::INLINE_ONEBOX_LOADING_CSS_CLASS}",
      )

      if element["class"] == Oneboxer::ONEBOX_CSS_CLASS
        wrapper = Nokogiri::XML::Node.new("div", element.document)
        wrapper[LINK_ATTRIBUTE] = "block"
        wrapper.add_child(link)
        wrapper.to_html
      else
        link[LINK_ATTRIBUTE] = "inline"
        link.to_html
      end
    end

    def self.lookup(links, guardian, include_media: false)
      routes =
        links.filter_map do |link|
          route = message_route(link[:url])
          [link, route] if route
        end
      return [] if routes.empty?

      messages =
        Message
          .with_deleted_threads
          .where(id: routes.map { |_, route| route[:message_id] })
          .includes(:user, :uploads, chat_channel: :chatable, thread: %i[channel original_message])
          .index_by { |message| message.id.to_s }

      channels = messages.values.filter_map(&:chat_channel).uniq
      category_ids = channels.select(&:category_channel?).map(&:chatable_id)
      allowed_category_ids =
        if guardian.is_anonymous?
          nil
        else
          Category.post_create_allowed(guardian).where(id: category_ids).pluck(:id).to_set
        end

      direct_messages = channels.select(&:direct_message_channel?).filter_map(&:chatable)
      ActiveRecord::Associations::Preloader.new(records: direct_messages, associations: :users).call

      allowed_channels =
        channels
          .filter do |channel|
            guardian.can_join_chat_channel?(
              channel,
              post_allowed_category_ids: allowed_category_ids,
            ) || guardian.can_preview_anonymous_public_chat_channel?(channel)
          end
          .to_set

      routes.filter_map do |link, route|
        message = messages[route[:message_id]]
        next if !message&.user || !allowed_channels.include?(message.chat_channel)
        next if message.chat_channel_id.to_s != route[:channel_id]

        thread = message.thread
        next if route[:thread_id] && thread&.id.to_s != route[:thread_id]
        next if thread && !guardian.can_see_chat_thread?(thread)

        preview = { url: link[:url], title: InlineOneboxHandler.message_title(message) }
        if link[:block] == true
          preview[:html] = OneboxHandler.message_onebox(message, thread, include_media:)
        end
        preview
      end
    end

    def self.message_route(url)
      return if !url.is_a?(String) || url.bytesize > 2048 || !url.include?("/chat/c/")

      route = Discourse.route_for(url)
      return if route&.dig(:controller) != "chat/chat" || route[:action] != "respond"
      return if !route[:channel_id]&.match?(/\A[1-9]\d*\z/)
      return if !route[:message_id]&.match?(/\A[1-9]\d*\z/)

      route
    end
    private_class_method :message_route
  end
end
