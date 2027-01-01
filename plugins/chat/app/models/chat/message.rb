# frozen_string_literal: true

module Chat
  class Message < ActiveRecord::Base
    include Trashable
    include TypeMappable
    include HasCustomFields

    self.table_name = "chat_messages"

    BAKED_VERSION = 2
    EXCERPT_LENGTH = 150
    SLASH_COMMAND_PATTERNS = {
      me: {
        pattern: %r{\A/me[ \t]+([^\r\n]+)\z},
        formatter: :action,
      },
      shrug: {
        pattern: %r{\A/shrug(?:[ \t]+([^\r\n]+))?\z},
        text: "¯\\_(ツ)_/¯",
      },
      tableflip: {
        pattern: %r{\A/tableflip(?:[ \t]+([^\r\n]+))?\z},
        text: "(╯°□°)╯︵ ┻━┻",
      },
    }.freeze

    attribute :has_oneboxes, default: false

    belongs_to :chat_channel, class_name: "Chat::Channel"
    belongs_to :user
    belongs_to :in_reply_to, class_name: "Chat::Message", autosave: true
    belongs_to :last_editor, class_name: "User"
    belongs_to :thread, class_name: "Chat::Thread", optional: true, autosave: true

    has_many :interactions,
             class_name: "Chat::MessageInteraction",
             dependent: :destroy,
             foreign_key: :chat_message_id
    has_many :replies,
             -> { with_deleted },
             class_name: "Chat::Message",
             foreign_key: "in_reply_to_id",
             dependent: :nullify
    has_many :revisions,
             class_name: "Chat::MessageRevision",
             dependent: :destroy,
             foreign_key: :chat_message_id
    has_many :reactions,
             class_name: "Chat::MessageReaction",
             dependent: :destroy,
             foreign_key: :chat_message_id
    has_many :bookmarks,
             -> do
               unscope(where: :bookmarkable_type).where(
                 bookmarkable_type: Chat::Message.polymorphic_name,
               )
             end,
             as: :bookmarkable,
             dependent: :destroy
    has_many :upload_references,
             -> { unscope(where: :target_type).where(target_type: Chat::Message.polymorphic_name) },
             dependent: :destroy,
             foreign_key: :target_id
    has_many :uploads, through: :upload_references, class_name: "::Upload"

    has_many :hotlinked_media,
             dependent: :destroy,
             foreign_key: :chat_message_id,
             class_name: "Chat::MessageHotlinkedMedia"

    has_one :chat_webhook_event,
            dependent: :destroy,
            class_name: "Chat::WebhookEvent",
            foreign_key: :chat_message_id
    has_many :chat_mentions,
             dependent: :destroy,
             class_name: "Chat::Mention",
             foreign_key: :chat_message_id
    has_one :pinned_message,
            class_name: "Chat::PinnedMessage",
            foreign_key: :chat_message_id,
            dependent: :destroy
    has_many :user_mentions,
             dependent: :destroy,
             class_name: "Chat::UserMention",
             foreign_key: :chat_message_id
    has_many :group_mentions,
             dependent: :destroy,
             class_name: "Chat::GroupMention",
             foreign_key: :chat_message_id
    has_one :all_mention,
            dependent: :destroy,
            class_name: "Chat::AllMention",
            foreign_key: :chat_message_id
    has_one :here_mention,
            dependent: :destroy,
            class_name: "Chat::HereMention",
            foreign_key: :chat_message_id
    has_one :message_search_data, dependent: :destroy, foreign_key: :chat_message_id

    scope :in_public_channel,
          -> do
            joins(:chat_channel).where(
              chat_channel: {
                chatable_type: Chat::Channel.public_channel_chatable_types,
              },
            )
          end
    scope :in_dm_channel,
          -> do
            joins(:chat_channel).where(
              chat_channel: {
                chatable_type: Chat::Channel.direct_channel_chatable_types,
              },
            )
          end
    scope :created_before, ->(date) { where("chat_messages.created_at < ?", date) }
    scope :uncooked, -> { where("cooked_version <> ? or cooked_version IS NULL", BAKED_VERSION) }
    class DeletedThreadPredicate < Arel::Nodes::Grouping
      def fetch_attribute
        yield Arel::Attributes::Attribute.new(Chat::Message.arel_table, "deleted_thread")
      end
    end
    private_constant :DeletedThreadPredicate

    # Replies of an effective thread are only reachable through the thread, so they
    # are hidden once the thread's original message is trashed or purged. Replies in
    # channels with threading disabled stay in the channel timeline and are unaffected.
    scope :excluding_deleted_threads,
          -> do
            current_table = respond_to?(:table) ? table : arel_table
            threads = Chat::Thread.arel_table
            channels = Chat::Channel.arel_table
            original_messages = Arel::Table.new(:chat_messages, as: "original_messages")

            live_original_exists =
              original_messages
                .project(Arel.sql("1"))
                .where(
                  original_messages[:id].eq(threads[:original_message_id]).and(
                    original_messages[:deleted_at].eq(nil),
                  ),
                )
                .exists

            deleted_thread_exists =
              threads
                .project(Arel.sql("1"))
                .join(channels)
                .on(channels[:id].eq(threads[:channel_id]))
                .where(
                  threads[:id]
                    .eq(current_table[:thread_id])
                    .and(threads[:original_message_id].not_eq(current_table[:id]))
                    .and(threads[:force].eq(true).or(channels[:threading_enabled].eq(true)))
                    .and(live_original_exists.not),
                )
                .exists

            where(
              DeletedThreadPredicate.new(
                current_table[:thread_id].eq(nil).or(deleted_thread_exists.not),
              ),
            )
          end
    default_scope { excluding_deleted_threads }
    scope :with_deleted_threads, -> { unscope(where: :deleted_thread) }
    scope :with_deleted, -> { unscope(where: %i[deleted_at deleted_thread]) }

    # Messages that render in the channel's main stream
    scope :channel_stream, -> { where(<<~SQL) }
        chat_messages.thread_id IS NULL
          OR chat_messages.broadcasted
          OR EXISTS (
            SELECT 1
            FROM chat_threads
            WHERE chat_threads.id = chat_messages.thread_id
              AND chat_threads.original_message_id = chat_messages.id
          )
      SQL

    before_save { ensure_last_editor_id }

    normalizes :blocks,
               with: ->(blocks) do
                 return if !blocks

                 # automatically assigns unique IDs
                 blocks.each do |block|
                   block["schema_version"] = 1
                   block["block_id"] ||= SecureRandom.uuid
                   block["elements"].each do |element|
                     element["schema_version"] = 1
                     element["action_id"] ||= SecureRandom.uuid if element["type"] == "button"
                   end
                 end
               end

    def self.polymorphic_class_mapping = { "ChatMessage" => Chat::Message }

    validates :cooked, length: { maximum: 20_000 }

    validates_with Chat::MessageBlocksValidator

    validate :validate_message
    def validate_message
      WatchedWordsValidator.new(attributes: [:message]).validate(self) if !user&.bot?

      if new_record? || changed.include?("message")
        Chat::DuplicateMessageValidator.new(self).validate
      end

      if uploads.empty? && message_too_short?
        errors.add(
          :base,
          I18n.t(
            "chat.errors.minimum_length_not_met",
            count: SiteSetting.chat_minimum_message_length,
          ),
        )
      end

      if message_too_long?
        errors.add(
          :base,
          I18n.t("chat.errors.message_too_long", count: SiteSetting.chat_maximum_message_length),
        )
      end
    end

    def build_excerpt(strip_links: true)
      # just show the URL if the whole message is a URL, because we cannot excerpt oneboxes
      urls = PrettyText.extract_links(cooked).map(&:url)
      if urls.present?
        regex = %r{^[^:]+://}
        clean_urls = urls.map { |url| url.sub(regex, "") }
        if message.gsub(regex, "").split.sort == clean_urls.sort
          return(
            if strip_links
              PrettyText.excerpt(urls.join(" "), EXCERPT_LENGTH)
            else
              PrettyText.excerpt(urls_as_links(urls), EXCERPT_LENGTH, strip_links: false)
            end
          )
        end
      end

      # upload-only messages are better represented as the filename
      return upload_filename_excerpt if cooked.blank? && uploads.present?

      # this may return blank for some complex things like quotes, that is acceptable
      PrettyText.excerpt(cooked, EXCERPT_LENGTH, strip_links:, keep_mentions: true)
    end

    def excerpt_for_display
      return upload_filename_excerpt if only_uploads?

      excerpt || build_excerpt
    end

    def cooked_for_excerpt
      (cooked.blank? && uploads.present?) ? "<p>#{upload_filename_excerpt}</p>" : cooked
    end

    def push_notification_excerpt
      Emoji.gsub_emoji_to_unicode(message).truncate(400)
    end

    def only_uploads?
      message.blank? && uploads.present?
    end

    def to_markdown
      upload_markdown =
        upload_references.includes(:upload).order(:created_at).map(&:to_markdown).reject(&:empty?)

      return message if upload_markdown.empty?

      return ["#{message}\n"].concat(upload_markdown).join("\n") if message.present?

      upload_markdown.join("\n")
    end

    def cook
      ensure_last_editor_id

      self.cooked =
        self.class.cook(
          message,
          user_id: last_editor_id,
          hashtag_user_ids: hashtag_user_ids,
          chat_channel: chat_channel,
          author_username: user&.username,
        )
      self.cooked_version = BAKED_VERSION

      invalidate_parsed_mentions
    end

    def hashtag_user_ids
      [user_id, last_editor_id].compact
    end

    def rebake!(invalidate_oneboxes: false, priority: nil, skip_notifications: false)
      ensure_last_editor_id
      args = { chat_message_id: id }
      args[:invalidate_oneboxes] = true if invalidate_oneboxes
      args[:skip_notifications] = true if skip_notifications
      args[:queue] = priority.to_s if priority && priority != :normal
      Jobs.enqueue(Jobs::Chat::ProcessMessage, args)
    end

    MARKDOWN_FEATURES = %w[
      anchor
      bbcode-block
      bbcode-inline
      code
      category-hashtag
      censored
      chat-transcript
      discourse-local-dates
      emoji
      inlineEmoji
      html-img
      hashtag-autocomplete
      mentions
      unicodeUsernames
      onebox
      quotes
      spoiler-alert
      table
      text-post-process
      upload-protocol
      watched-words
      chat-html-inline
    ]

    MARKDOWN_IT_RULES = %w[
      autolink
      list
      backticks
      newline
      code
      fence
      image
      table
      linkify
      link
      strikethrough
      blockquote
      emphasis
      replacements
      escape
      entity
    ]

    def self.markdown_options(opts = {})
      bot = opts[:user_id] && opts[:user_id].negative?

      features = MARKDOWN_FEATURES.dup
      features << "image-grid" if bot
      features << "emojiShortcuts" if SiteSetting.enable_emoji_shortcuts

      rules = MARKDOWN_IT_RULES.dup
      rules << "heading" if bot

      # A rule in our Markdown pipeline may have Guardian checks that require a
      # user to be present. The last editing user of the message will be more
      # generally up to date than the creating user.
      options = {
        features_override: features + DiscoursePluginRegistry.chat_markdown_features.to_a,
        markdown_it_rules: rules,
        force_quote_link: true,
        onebox_limit: PrettyText::NO_ONEBOX_LIMIT,
        user_id: opts[:user_id],
        hashtag_user_ids: opts[:hashtag_user_ids],
        hashtag_context: "chat-composer",
      }
      options[:hashtag_destination] = opts[:chat_channel] if opts.key?(:chat_channel)
      options
    end

    def self.cook(message, opts = {})
      slash_command = match_slash_command(message, opts[:author_username])
      message_to_cook = slash_command ? slash_command[:content] : message

      cooked = PrettyText.cook(message_to_cook, markdown_options(opts))
      cooked = format_slash_command(cooked, slash_command, opts[:author_username]) if slash_command

      result =
        Oneboxer.apply(cooked) do |url|
          if opts[:invalidate_oneboxes]
            Oneboxer.invalidate(url)
            InlineOneboxer.invalidate(url)
          end
          onebox = Oneboxer.cached_onebox(url)
          onebox
        end

      cooked = result.to_html if result.changed?
      cooked
    end

    def action?
      SLASH_COMMAND_PATTERNS.any? do |_, command|
        command[:formatter] == :action && message&.match?(command[:pattern])
      end
    end

    def self.match_slash_command(message, author_username)
      return if message.blank?

      SLASH_COMMAND_PATTERNS.each do |name, command|
        next if command[:formatter] == :action && author_username.blank?
        next if !(match = message.match(command[:pattern]))

        return { name:, content: match[1].to_s, **command }
      end

      nil
    end
    private_class_method :match_slash_command

    def self.format_slash_command(cooked, command, author_username)
      if command[:formatter] == :action
        format_action(cooked, author_username)
      else
        append_command_text(cooked, command[:text])
      end
    end
    private_class_method :format_slash_command

    def self.format_action(cooked, author_username)
      fragment = Loofah.html5_fragment(cooked)
      elements = fragment.children.select(&:element?)
      return cooked if elements.length != 1 || elements.first.name != "p"

      paragraph = elements.first
      emphasis = Nokogiri::XML::Node.new("em", fragment.document)
      emphasis["class"] = "chat-message-action"
      emphasis.add_child(Nokogiri::XML::Text.new("#{author_username} ", fragment.document))
      paragraph.children.to_a.each { |child| emphasis.add_child(child) }
      paragraph.add_child(emphasis)

      fragment.to_html
    end
    private_class_method :format_action

    def self.append_command_text(cooked, text)
      fragment = Loofah.html5_fragment(cooked)
      elements = fragment.children.select(&:element?)
      return cooked if elements.length > 1
      return cooked if elements.one? && elements.first.name != "p"

      paragraph = elements.first || Nokogiri::XML::Node.new("p", fragment.document)
      fragment.add_child(paragraph) if elements.empty?
      separator = paragraph.children.empty? ? "" : " "
      paragraph.add_child(Nokogiri::XML::Text.new("#{separator}#{text}", fragment.document))

      fragment.to_html
    end
    private_class_method :append_command_text

    def full_url
      "#{Discourse.base_url_no_prefix}#{url}"
    end

    def removal_notice_reference
      reference =
        I18n.t(
          "system_messages.flagged_chat_message_removed.message_reference",
          locale: user.effective_locale,
        )
      link = removal_notice_url
      link ? "[#{reference}](#{link})" : reference
    end

    def url
      if in_thread?
        "#{channel_path}/t/#{thread_id}/#{id}"
      else
        "#{channel_path}/#{id}"
      end
    end

    def upsert_mentions
      upsert_user_mentions
      upsert_group_mentions
      create_or_delete_all_mention
      create_or_delete_here_mention
    end

    def in_thread?
      thread_id.present? && (chat_channel.threading_enabled || thread&.force)
    end

    def thread_reply?
      in_thread? && !thread_om?
    end

    def thread_om?
      in_thread? && thread&.original_message_id == id
    end

    def channel_stream?
      !in_thread? || thread_om? || broadcasted?
    end

    def parsed_mentions
      @parsed_mentions ||= Chat::ParsedMentions.new(self)
    end

    def invalidate_parsed_mentions
      @parsed_mentions = nil
    end

    private

    def removal_notice_url
      return if chat_channel.blank? || chat_channel.trashed?
      return unless SiteSetting.chat_enabled && user.user_option.chat_enabled

      guardian = user.guardian
      return unless guardian.can_join_chat_channel?(chat_channel)
      return full_url unless in_thread?

      channel_url = "#{Discourse.base_url_no_prefix}#{channel_path}"
      return "#{channel_url}/#{id}" if thread_om?
      return channel_url unless thread && guardian.can_see_chat_thread?(thread)

      full_url
    end

    def channel_path
      "#{Discourse.base_path}/chat/c/-/#{chat_channel_id}"
    end

    def upload_filename_excerpt
      ERB::Util.html_escape(uploads.first.original_filename.truncate(EXCERPT_LENGTH, omission: ""))
    end

    def urls_as_links(urls)
      html =
        urls.map { |url| "<a href=\"#{CGI.escapeHTML(url)}\">#{CGI.escapeHTML(url)}</a>" }.join(" ")
      doc = Nokogiri::HTML5.fragment(html)
      PrettyText.add_rel_attributes_to_user_content(
        doc,
        SiteSetting.add_rel_nofollow_to_user_content,
      )
      doc.to_html
    end

    def delete_mentions(mention_type, target_ids)
      chat_mentions.where(type: mention_type, target_id: target_ids).destroy_all
    end

    def insert_mentions(type, target_ids)
      return if target_ids.empty?

      mentions =
        target_ids.map { |target_id| { chat_message_id: id, target_id: target_id, type: type } }

      Chat::Mention.insert_all(mentions)
    end

    def message_too_short?
      message.length < SiteSetting.chat_minimum_message_length
    end

    def message_too_long?
      message.length > SiteSetting.chat_maximum_message_length
    end

    def ensure_last_editor_id
      self.last_editor_id ||= user_id
    end

    def create_or_delete_all_mention
      if !parsed_mentions.has_global_mention && all_mention.present?
        all_mention.destroy!
        association(:all_mention).reload
      elsif parsed_mentions.has_global_mention && all_mention.blank?
        build_all_mention.save!
      end
    end

    def create_or_delete_here_mention
      if !parsed_mentions.has_here_mention && here_mention.present?
        here_mention.destroy!
        association(:here_mention).reload
      elsif parsed_mentions.has_here_mention && here_mention.blank?
        build_here_mention.save!
      end
    end

    def upsert_group_mentions
      old_mentions = group_mentions.pluck(:target_id)
      new_mentions = parsed_mentions.groups_to_mention.pluck(:id)
      delete_mentions("Chat::GroupMention", old_mentions - new_mentions)
      insert_mentions("Chat::GroupMention", new_mentions - old_mentions)
    end

    def upsert_user_mentions
      old_mentions = user_mentions.pluck(:target_id)
      new_mentions = parsed_mentions.direct_mentions.pluck(:id)
      delete_mentions("Chat::UserMention", old_mentions - new_mentions)
      insert_mentions("Chat::UserMention", new_mentions - old_mentions)

      # add users to threads when they are mentioned to track read status
      return if new_mentions.empty? || !in_thread?
      User.where(id: new_mentions).each { |user| thread.add(user, notification_level: :normal) }
    end
  end
end

# == Schema Information
#
# Table name: chat_messages
#
#  id              :bigint           not null, primary key
#  blocks          :jsonb
#  broadcasted     :boolean          default(FALSE), not null
#  cooked          :text
#  cooked_version  :integer
#  created_by_sdk  :boolean          default(FALSE), not null
#  deleted_at      :datetime
#  excerpt         :string(1000)
#  message         :text
#  streaming       :boolean          default(FALSE), not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  chat_channel_id :bigint           not null
#  deleted_by_id   :integer
#  in_reply_to_id  :bigint
#  last_editor_id  :integer          not null
#  thread_id       :bigint
#  user_id         :integer
#
# Indexes
#
#  idx_chat_messages_by_created_at_not_deleted            (created_at) WHERE (deleted_at IS NULL)
#  idx_chat_messages_by_thread_id_not_deleted             (thread_id) WHERE (deleted_at IS NULL)
#  idx_chat_messages_thread_id_id_user_id_not_deleted     (thread_id,id) WHERE (deleted_at IS NULL)
#  index_chat_messages_on_chat_channel_id_and_created_at  (chat_channel_id,created_at)
#  index_chat_messages_on_chat_channel_id_and_id          (chat_channel_id,id) WHERE (deleted_at IS NOT NULL)
#  index_chat_messages_on_in_reply_to_id                  (in_reply_to_id) WHERE (in_reply_to_id IS NOT NULL)
#  index_chat_messages_on_last_editor_id                  (last_editor_id)
#  index_chat_messages_on_thread_id                       (thread_id)
#
