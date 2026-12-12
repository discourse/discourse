# frozen_string_literal: true

module DiscourseAi
  module AiBot
    class Playground
      BYPASS_AI_REPLY_CUSTOM_FIELD = "discourse_ai_bypass_ai_reply"
      BOT_USER_PREF_ID_CUSTOM_FIELD = "discourse_ai_bot_user_pref_id"
      # 10 minutes is enough for vast majority of cases
      # there is a small chance that some reasoning models may take longer
      MAX_STREAM_DELAY_SECONDS = 600
      HTTP_REPLY_FRAME_INTERVAL = 0.1

      attr_reader :bot

      # An abstraction to manage the bot and topic interactions.
      # The bot will take care of completions while this class updates the topic title
      # and stream replies.

      def self.find_chat_agent(message, channel, user)
        modality = channel.direct_message_channel? ? :chat_direct_message : :chat_channel_mention
        candidates =
          AiAgent.allowed_modalities(
            user: user,
            allow_chat_direct_messages: modality == :chat_direct_message,
            allow_chat_channel_mentions: modality == :chat_channel_mention,
          )

        if modality == :chat_direct_message
          candidates.find { |agent| agent[:user_id].in?(channel.allowed_user_ids) }
        elsif message.message.include?("@")
          mentions = message.parsed_mentions.parsed_direct_mentions
          candidates.find { |agent| mentions.include?(agent[:username]) }
        end
      end

      def self.schedule_chat_reply(message, channel, user, context)
        return if !SiteSetting.ai_bot_enabled

        all_chat =
          AiAgent.allowed_modalities(
            allow_chat_channel_mentions: true,
            allow_chat_direct_messages: true,
          )
        return if all_chat.blank?
        return if all_chat.any? { |agent| agent[:user_id] == user.id }

        agent = find_chat_agent(message, channel, user)
        return if agent.blank?

        modality = channel.direct_message_channel? ? :chat_direct_message : :chat_channel_mention
        route =
          ConversationRoute.resolve(
            authorization_user: user,
            modality:,
            agent_id: agent[:id],
            selection_source: :snapshot,
          )
        return if route.agent_record.external_bot?

        post_ids = context.dig(:context, :post_ids) if context.is_a?(Hash)

        ::Jobs.enqueue(
          :create_ai_chat_reply,
          channel_id: channel.id,
          message_id: message.id,
          agent_id: route.agent_id,
          bot_user_id: route.speaker.id,
          llm_model_id: route.llm_model_id,
          model_selection_source: route.model_source.to_s,
          authorization_user_id: user.id,
          context_post_ids: post_ids,
        )
      rescue ConversationRoute::Error => error
        Rails.logger.warn("Unable to schedule AI chat reply: #{error.message}")
        report_chat_route_error(
          message:,
          channel:,
          authorization_user: user,
          agent_id: agent&.dig(:id),
          speaker_id: agent&.dig(:user_id),
          details: error.message,
        )
      end

      def self.report_chat_route_error(
        message:,
        channel:,
        authorization_user:,
        agent_id:,
        details:,
        speaker_id: nil
      )
        return if message.blank? || channel.blank? || authorization_user.blank?
        return if !authorization_user.guardian.can_join_chat_channel?(channel)
        return if !authorization_user.guardian.can_create_chat_message?

        agent_record = AiAgent.find_by(id: agent_id)
        return if agent_record&.external_bot?

        speaker = User.find_by(id: speaker_id)
        if speaker.blank? || !speaker.active? || agent_record&.user_id != speaker.id ||
             !speaker.guardian.can_join_chat_channel?(channel)
          modality = channel.direct_message_channel? ? :chat_direct_message : :chat_channel_mention
          agent = DiscourseAi::Agents::Agent.find_by(user: authorization_user, id: agent_id.to_i)
          allowed =
            (
              if modality == :chat_direct_message
                agent&.allow_chat_direct_messages
              else
                agent&.allow_chat_channel_mentions
              end
            )
          return if !allowed

          speaker = AiAgent.find_by(id: agent.id)&.user
          if speaker.blank? || !speaker.active? || !speaker.guardian.can_join_chat_channel?(channel)
            return
          end
        end

        ChatSDK::Message.create(
          raw: I18n.t("discourse_ai.ai_bot.reply_error", details:),
          channel_id: channel.id,
          guardian: speaker.guardian,
          thread_id: message.thread_id,
          in_reply_to_id: channel.direct_message_channel? ? message.id : nil,
          force_thread: message.thread_id.nil? && channel.direct_message_channel?,
          enforce_membership: !channel.direct_message_channel?,
        )
      end

      def self.is_bot_user_id?(user_id)
        user_id.to_i <= 0
      end

      def self.schedule_reply(
        post,
        authorization_user: post.user,
        requested_agent_id: nil,
        requested_model_id: nil
      )
        return if is_bot_user_id?(post.user_id)
        return if post.custom_fields[BYPASS_AI_REPLY_CUSTOM_FIELD].present?
        # Notices such as "removed_user" are not conversation turns. Routing them would re-add
        # a bot that was just removed from the PM.
        return if post.post_type.in?(Post.types.values_at(:small_action, :moderator_action))

        private_message = post.topic.private_message?
        modality = private_message ? :personal_message : :topic_mention
        mentionables =
          AiAgent.allowed_modalities(
            user: authorization_user,
            allow_personal_messages: private_message,
            allow_topic_mentions: !private_message,
          )
        mentions = post.mentions.map(&:downcase)
        if post.reply_to_post_number && post.reply_to_post&.user
          mentions << post.reply_to_post.user.username_lower
        end
        mentioned_agent = mentionables.find { |agent| mentions.include?(agent[:username]) }
        legacy_model_id = mentioned_legacy_model_id(mentions)
        topic_agent_id = post.topic.custom_fields[TOPIC_AI_AGENT_ID_FIELD].presence
        if !private_message && mentioned_agent.blank? && legacy_model_id.blank?
          return
        elsif !mentioned_agent && post.reply_to_post_number && !post.reply_to_post&.user&.bot?
          return
        end

        requested_or_topic_agent_id = requested_agent_id.presence || topic_agent_id
        authorized_agent_id =
          mentionables.find { |agent| agent[:id] == requested_or_topic_agent_id.to_i }&.dig(:id)
        authorized_agent_id ||= mentioned_agent&.dig(:id)
        addressed_agent_user_id =
          if requested_agent_id.present?
            AiAgent.where(id: requested_agent_id.to_i).pick(:user_id)
          elsif mentioned_agent
            mentioned_agent[:user_id]
          elsif topic_agent_id
            AiAgent.where(id: topic_agent_id.to_i).pick(:user_id)
          end
        recipient_user =
          if addressed_agent_user_id
            User.find_by(id: addressed_agent_user_id)
          else
            legacy_recipient_for(post.topic, mentionables)
          end

        if private_message && mentioned_agent.blank? && topic_agent_id.blank? &&
             recipient_user.blank?
          return
        end

        route =
          ConversationRoute.resolve(
            authorization_user:,
            modality:,
            agent_id: requested_agent_id.presence || mentioned_agent&.dig(:id) || topic_agent_id,
            llm_model_id: requested_model_id.presence || legacy_model_id,
            topic: post.topic,
            recipient_user:,
            selection_source: requested_model_id.present? || legacy_model_id ? :request : :topic,
          )

        topic_model_id = post.topic.custom_fields[TOPIC_AI_LLM_MODEL_ID_FIELD].presence
        turn_only_agent_mention =
          requested_agent_id.blank? && mentioned_agent.present? && topic_agent_id.present? &&
            mentioned_agent[:id] != topic_agent_id.to_i
        normalize_topic_route!(
          post.topic,
          route,
          persist_agent: requested_agent_id.present? || topic_agent_id.blank?,
          persist_model:
            requested_model_id.present? || requested_agent_id.present? ||
              ((topic_model_id.blank? || route.replaced_topic_model) && !turn_only_agent_mention),
        )
        if private_message
          membership = add_agent_to_private_message!(post.topic, route.speaker)
          if route.agent_record.external_bot? && membership.previously_new_record?
            post.topic.notifier.watch_topic!(route.speaker.id, :plugin_changed)
          end
        end
        return if route.agent_record.external_bot?

        bot =
          DiscourseAi::Agents::Bot.as(
            route.speaker,
            agent: route.agent_class.new,
            model: route.model,
          )
        new(bot, model_selection_source: route.model_source).update_playground_with(
          post,
          authorization_user: route.authorization_user,
        )
      rescue ConversationRoute::Error => error
        Rails.logger.warn("Unable to schedule AI reply for post #{post.id}: #{error.message}")
        report_route_error(post, error, authorized_agent_id, authorization_user:)
      end

      def self.report_route_error(post, error, agent_id, authorization_user:)
        return if agent_id.blank? || authorization_user.blank?
        return if !authorization_user.guardian.can_create_post_on_topic?(post.topic)

        agent = DiscourseAi::Agents::Agent.find_by(user: authorization_user, id: agent_id.to_i)
        allowed =
          post.topic.private_message? ? agent&.allow_personal_messages : agent&.allow_topic_mentions
        return if !allowed

        speaker = AiAgent.find_by(id: agent.id)&.user
        return if speaker.blank? || !speaker.active?
        if post.topic.private_message? && !speaker.guardian.can_create_post_on_topic?(post.topic)
          return
        end

        PostCreator.create!(
          speaker,
          topic_id: post.topic_id,
          raw: I18n.t("discourse_ai.ai_bot.reply_error", details: error.message),
          skip_validations: true,
          skip_guardian: true,
          custom_fields: {
            POST_AI_AGENT_ID_FIELD => agent_id,
          },
        )
      end

      def self.reply_to_post(
        post:,
        user: nil,
        agent_id: nil,
        llm_model_id: nil,
        whisper: nil,
        add_user_to_pm: false,
        stream_reply: false,
        auto_set_title: false,
        silent_mode: false,
        feature_name: nil,
        attributed_user: nil,
        feature_context: nil
      )
        route =
          ConversationRoute.resolve(
            authorization_user: attributed_user || post.user,
            modality: :automation,
            agent_id:,
            llm_model_id:,
            speaker: user,
            selection_source: :snapshot,
            allow_general_fallback: false,
          )

        playground =
          new(
            DiscourseAi::Agents::Bot.as(
              route.speaker,
              agent: route.agent_class.new,
              model: route.model,
            ),
          )

        playground.reply_to(
          post,
          whisper: whisper,
          context_style: :topic,
          add_user_to_pm: add_user_to_pm,
          stream_reply: stream_reply,
          auto_set_title: auto_set_title,
          silent_mode: silent_mode,
          feature_name: feature_name,
          attributed_user: attributed_user,
          feature_context: feature_context,
          authorization_user_id: route.authorization_user&.id,
        )
      end

      def self.legacy_recipient_for(topic, mentionables)
        return if !topic.private_message?

        participant_ids = topic.topic_allowed_users.pluck(:user_id)
        agent_user_ids = participant_ids & mentionables.map { |agent| agent[:user_id] }
        model_user_ids = participant_ids & LlmModel.with_user.pluck(:user_id)
        recipient_ids = (agent_user_ids + model_user_ids).uniq

        preferred_user_id = topic.custom_fields[BOT_USER_PREF_ID_CUSTOM_FIELD].to_i
        if agent_user_ids.empty? && model_user_ids.include?(preferred_user_id)
          return User.find_by(id: preferred_user_id)
        end

        if recipient_ids.many?
          key = agent_user_ids.any? ? "ambiguous_agent" : "ambiguous_model"
          raise ConversationRoute::Error.new(
                  I18n.t("discourse_ai.ai_bot.errors.#{key}"),
                  param: :target_username,
                )
        end

        User.find_by(id: recipient_ids.first) if recipient_ids.one?
      end

      def self.mentioned_legacy_model_id(mentions)
        return if mentions.blank?

        matches = LlmModel.joins(:user).where(users: { username_lower: mentions }).pluck(:id)
        matches.one? ? matches.first : nil
      end

      def self.normalize_topic_route!(topic, route, persist_agent:, persist_model:)
        topic.with_lock do
          topic.custom_fields[TOPIC_AI_AGENT_ID_FIELD] = route.agent_id if persist_agent
          if route.agent_record.external_bot?
            if persist_agent || topic.custom_fields[TOPIC_AI_AGENT_ID_FIELD].to_i == route.agent_id
              topic.custom_fields.delete(TOPIC_AI_LLM_MODEL_ID_FIELD)
            end
          elsif persist_model
            topic.custom_fields[TOPIC_AI_LLM_MODEL_ID_FIELD] = route.llm_model_id
          end
          topic.save_custom_fields
        end
      end

      def self.add_agent_to_private_message!(topic, speaker)
        topic.topic_allowed_users.find_or_create_by!(user_id: speaker.id)
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
        topic.topic_allowed_users.find_by!(user_id: speaker.id)
      end

      def initialize(bot, model_selection_source: :snapshot)
        @bot = bot
        @model_selection_source = model_selection_source
      end

      def update_playground_with(post, authorization_user: post.user)
        schedule_bot_reply(post, authorization_user: authorization_user) if can_attach?(post)
      end

      def title_playground(post, user, allow_reply: nil)
        ConversationTitler.call(
          post,
          llm_model: bot.model,
          bot_user: bot.bot_user,
          user:,
          vision: include_image_uploads?,
          allow_reply:,
        )
      end

      def reply_to_chat_message(message, channel, context_post_ids, allow_reply: nil, **options)
        ReplyLock.synchronize(
          "discourse_ai:reply:chat:#{channel.id}:#{message.thread_id || "channel"}",
        ) do
          return if allow_reply && !allow_reply.call

          reply_to_chat_message_unlocked(
            message,
            channel,
            context_post_ids,
            allow_reply:,
            **options,
          )
        end
      end

      # Posts the queued tool action as its own chat message carrying the
      # Approve/Reject blocks, in the same thread as the bot's reply so it sits
      # with the conversation. It must be a fresh message (not an edit of the
      # reply): the chat client only renders blocks present at message creation.
      # Only direct messages get inline actions. Restricted category channels
      # can display a generic notice that links to the review queue.
      def post_chat_tool_approval(info, channel:, guardian:, thread_id:, fallback_in_reply_to_id:)
        direct_message = channel.direct_message_channel?
        return if !direct_message && !(info[:queue_only_chat] && channel.read_restricted?)

        message =
          ChatSDK::Message.create(
            raw: info[:details],
            channel_id: channel.id,
            guardian: guardian,
            thread_id: thread_id,
            in_reply_to_id: direct_message && !thread_id ? fallback_in_reply_to_id : nil,
            force_thread: direct_message && thread_id.blank?,
            enforce_membership: !direct_message,
            blocks:
              (
                unless info[:queue_only_chat]
                  DiscourseAi::AiBot::ChatToolApproval.pending_blocks(
                    info[:reviewable_id],
                    info: info,
                  )
                end
              ),
          )
        if message && info[:queue_only_chat]
          message.custom_fields[ChatToolApproval::QUEUE_NOTICE_FIELD] = info[:reviewable_id].to_s
          message.save_custom_fields
        end
        # handle a review queue decision that raced with posting the card
        if ReviewableAiToolAction.where(
             id: info[:reviewable_id],
             status: %i[approved rejected],
           ).exists?
          Jobs.enqueue(:resume_ai_tool_approval, reviewable_id: info[:reviewable_id])
        end
        message
      end

      def reply_to(post, allow_reply: nil, **options, &block)
        ReplyLock.synchronize("discourse_ai:reply:topic:#{post.topic_id}") do
          return if allow_reply && !allow_reply.call

          reply_to_unlocked(post, allow_reply:, **options, &block)
        end
      end

      def available_bot_usernames
        @bot_usernames ||=
          AiAgent
            .joins(:user)
            .pluck(:username)
            .concat(available_bot_users.map(&:username))
            .push(bot.bot_user.username)
            .uniq
      end

      def available_bot_user_ids
        @bot_ids ||=
          AiAgent
            .joins(:user)
            .pluck("users.id")
            .concat(available_bot_users.map(&:id))
            .push(bot.bot_user.id)
            .uniq
      end

      def include_image_uploads?
        bot.agent.class.vision_enabled
      end

      def include_document_uploads?
        bot.model.allowed_attachment_types.present?
      end

      private

      def reply_to_chat_message_unlocked(
        message,
        channel,
        context_post_ids,
        allow_reply: nil,
        custom_instructions: nil,
        additional_messages: []
      )
        agent_user = User.find(bot.agent.class.user_id)

        participants = channel.user_chat_channel_memberships.map { |m| m.user.username }

        context_post_ids = nil if !channel.direct_message_channel?

        if !channel.direct_message_channel?
          # we are interacting via mentions ... strip mention
          instruction_message = message.message.gsub(/@#{bot.bot_user.username}/i, "").strip
        end

        context_llm = bot.llm
        history_snapshot =
          DiscourseAi::Completions::HistorySnapshot.chat(
            message,
            guardian: message.user.guardian,
            bot_user_ids: available_bot_user_ids,
          )
        context =
          DiscourseAi::Agents::BotContext.new(
            participants: participants,
            custom_instructions: custom_instructions,
            message_id: message.id,
            channel_id: channel.id,
            context_post_ids: context_post_ids,
            messages:
              DiscourseAi::Completions::PromptMessagesBuilder.messages_from_chat(
                message,
                channel: channel,
                context_post_ids: context_post_ids,
                include_image_uploads: include_image_uploads?,
                include_document_uploads: include_document_uploads?,
                allowed_attachment_types: bot.model.allowed_attachment_types,
                max_messages: DiscourseAi::Completions::PromptMessagesBuilder::MAX_CONTEXT_MESSAGES,
                history_snapshot: history_snapshot,
                tokenizer: context_llm.tokenizer,
                bot_user_ids: available_bot_user_ids,
                instruction_message: instruction_message,
              ),
            user: message.user,
            allow_tool_discovery: true,
            skip_show_thinking: true,
            cancel_manager: DiscourseAi::Completions::CancelManager.new,
          )

        context.user_turn_count = history_snapshot.user_turn_count
        context.protected_message_count = additional_messages.length + 1
        context.history_snapshot = history_snapshot
        context.messages.concat(additional_messages)
        allow_reply ||=
          private_reply_guard(
            context,
            reply_user_id: agent_user.id,
          ) if channel.direct_message_channel?
        context.allow_reply = allow_reply

        reply = nil
        guardian = agent_user.guardian

        force_thread = message.thread_id.nil? && channel.direct_message_channel?
        in_reply_to_id = channel.direct_message_channel? ? message.id : nil

        streamer =
          ChatStreamer.new(
            message: message,
            channel: channel,
            guardian: guardian,
            thread_id: message.thread_id,
            in_reply_to_id: in_reply_to_id,
            force_thread: force_thread,
            cancel_manager: context.cancel_manager,
            allow_reply:,
          )
        streamer.track_tools(context)

        pending_approvals = []
        new_prompts =
          bot.reply(context) do |partial, placeholder, type|
            # no support for thinking by design
            next if type == :thinking || type == :partial_tool
            if type == :chat_approval
              pending_approvals << partial
              next
            end
            streamer << partial
          end

        reply = streamer.done(pending_approvals: pending_approvals.size)
        streamer = nil
        return if allow_reply && !allow_reply.call

        if reply
          reply.custom_fields[CHAT_MESSAGE_AI_LLM_NAME_FIELD] = bot.model.display_name
          reply.custom_fields[CHAT_MESSAGE_AI_LLM_MODEL_ID_FIELD] = bot.model.id
          reply.custom_fields[CHAT_MESSAGE_AI_AGENT_ID_FIELD] = bot.agent.id
          reply.custom_fields[CHAT_MESSAGE_AI_AGENT_AUTHORIZATION_USER_ID_FIELD] = message.user_id
          reply.save_custom_fields
        end
        if new_prompts.length > 1 && reply
          ChatMessageCustomPrompt.create!(message_id: reply.id, custom_prompt: new_prompts)
        end

        pending_approvals.each do |pending_approval|
          break if allow_reply && !allow_reply.call

          post_chat_tool_approval(
            pending_approval,
            channel: channel,
            guardian: guardian,
            thread_id: reply&.thread_id || message.reload.thread_id,
            fallback_in_reply_to_id: message.id,
          )
        end

        reply
      rescue DiscourseAi::Completions::ContextPreparation::Error,
             LlmQuotaUsage::QuotaExceededError => error
        if error.is_a?(DiscourseAi::Completions::ContextPreparation::Error) &&
             error.reason == "cancelled"
          return
        end
        return if allow_reply && !allow_reply.call

        partial_context = context&.partial_raw_context
        if streamer
          streamer.paragraph(error.message)
          reply = streamer.reply
          if reply && partial_context.present?
            preserved = partial_context
            if preserved.last && [nil, "model"].include?(preserved.last[2])
              preserved.last[0] = "#{preserved.last[0]}\n\n#{error.message}"
            else
              preserved << [
                error.message,
                agent_user.username,
                nil,
                nil,
                nil,
                nil,
                nil,
                partial_context.first[7],
              ]
            end
            if !allow_reply || allow_reply.call
              ChatMessageCustomPrompt.create!(message_id: reply.id, custom_prompt: preserved)
            end
          end
        else
          ChatSDK::Message.create(
            raw: error.message,
            channel_id: channel.id,
            guardian: agent_user.guardian,
            thread_id: message.thread_id,
            in_reply_to_id: channel.direct_message_channel? ? message.id : nil,
            force_thread: message.thread_id.nil? && channel.direct_message_channel?,
            enforce_membership: !channel.direct_message_channel?,
          )
        end
        nil
      rescue LlmCreditAllocation::CreditLimitExceeded => e
        streamer&.stop_typing
        return if allow_reply && !allow_reply.call

        reset_time = e.allocation&.formatted_reset_time || ""
        locale_key = message.user.admin? ? "limit_exceeded_admin" : "limit_exceeded_user"
        error_message =
          I18n.t("discourse_ai.llm_credit_allocation.#{locale_key}", reset_time: reset_time)

        # Convert HTML links to markdown format for chat
        error_message =
          error_message.gsub(%r{<a\s+href=['"]([^'"]+)['"][^>]*>([^<]+)</a>}i, '[\2](\1)')

        error_reply =
          if streamer&.reply
            # The reply may already show what the bot was doing.
            streamer.paragraph(error_message)
            streamer.reply
          else
            ChatSDK::Message.create(
              raw: error_message,
              channel_id: channel.id,
              guardian: guardian,
              thread_id: message.thread_id,
              in_reply_to_id: in_reply_to_id,
              force_thread: force_thread,
              enforce_membership: !channel.direct_message_channel?,
            )
          end

        if error_reply && context&.partial_raw_context.present? &&
             (!allow_reply || allow_reply.call)
          entries = context.partial_raw_context
          entries << [error_message, agent_user.username, nil, nil, nil, nil, nil, entries.first[7]]
          ChatMessageCustomPrompt.create!(message_id: error_reply.id, custom_prompt: entries)
        end
        nil
      ensure
        streamer.done if streamer
      end

      def reply_to_unlocked(
        post,
        allow_reply: nil,
        custom_instructions: nil,
        additional_messages: [],
        whisper: nil,
        context_style: nil,
        add_user_to_pm: true,
        stream_reply: nil,
        auto_set_title: true,
        silent_mode: false,
        feature_name: nil,
        existing_reply_post: nil,
        append_to_existing_reply: false,
        cancel_manager: nil,
        attributed_user: nil,
        feature_context: nil,
        authorization_user_id: nil,
        visibility_user: post.user,
        conversation_modality: nil,
        &blk
      )
        # this is a multithreading issue
        # post custom prompt is needed and it may not
        # be properly loaded, ensure it is loaded
        PostCustomPrompt.none

        if silent_mode
          auto_set_title = false
          stream_reply = false
        end

        reply = +""
        post_streamer = nil

        post_type =
          (
            if whisper || post.post_type == Post.types[:whisper]
              Post.types[:whisper]
            else
              Post.types[:regular]
            end
          )

        context_llm = bot.llm
        visibility_guardian = visibility_user.guardian
        history_snapshot =
          DiscourseAi::Completions::HistorySnapshot.post(
            post,
            guardian: visibility_guardian,
            bot_usernames: available_bot_usernames,
          )
        context =
          DiscourseAi::Agents::BotContext.new(
            post: post,
            user: attributed_user || visibility_user,
            guardian: visibility_guardian,
            custom_instructions: custom_instructions,
            feature_name: feature_name.presence || "bot",
            allow_tool_discovery: feature_name.blank? || feature_name == "bot",
            feature_context: feature_context,
            conversation_modality:,
            authorization_user_id:,
            messages:
              DiscourseAi::Completions::PromptMessagesBuilder.messages_from_post(
                post,
                guardian: visibility_guardian,
                style: context_style,
                max_posts: DiscourseAi::Completions::PromptMessagesBuilder::MAX_CONTEXT_MESSAGES,
                history_snapshot: history_snapshot,
                tokenizer: context_llm.tokenizer,
                include_image_uploads: include_image_uploads?,
                include_document_uploads: include_document_uploads?,
                allowed_attachment_types: bot.model.allowed_attachment_types,
                bot_usernames: available_bot_usernames,
              ),
          )

        context.user_turn_count = history_snapshot.user_turn_count
        context.protected_message_count = additional_messages.length + 1
        context.history_snapshot = history_snapshot
        context.whisper_reply =
          (existing_reply_post&.post_type || post_type) == Post.types[:whisper]
        context.messages.concat(additional_messages)

        reply_user = bot.bot_user
        if bot.agent.class.respond_to?(:user_id)
          reply_user = User.find_by(id: bot.agent.class.user_id) || reply_user
        end

        original_reply_raw = existing_reply_post&.raw
        if existing_reply_post
          if existing_reply_post.topic_id != post.topic_id ||
               !EntryPoint.ai_response?(existing_reply_post)
            raise Discourse::InvalidParameters.new(:reply_post_id)
          end

          reply_user = existing_reply_post.user

          if append_to_existing_reply
            reply << existing_reply_post.raw << "\n\n"
            previous_custom_prompts =
              existing_reply_post.post_custom_prompt&.custom_prompt.presence ||
                [[existing_reply_post.raw, reply_user.username]]
          end
        end

        stream_reply = post.topic.private_message? if stream_reply.nil?

        if post.topic.private_message?
          allow_reply ||=
            private_reply_guard(
              context,
              reply_user_id: reply_user.id,
              add_reply_user: add_user_to_pm,
            )
          self.class.add_agent_to_private_message!(post.topic, reply_user) if add_user_to_pm
        end
        context.allow_reply = allow_reply

        if stream_reply
          return if allow_reply && !allow_reply.call

          reply_post = existing_reply_post

          if !reply_post
            reply_post =
              PostCreator.create!(
                reply_user,
                topic_id: post.topic_id,
                raw: "",
                skip_validations: true,
                skip_jobs: true,
                post_type: post_type,
                skip_guardian: true,
                custom_fields: ai_custom_fields(authorization_user_id: authorization_user_id),
              )
            empty_reply_post = reply_post
          end

          save_ai_custom_fields(reply_post, authorization_user_id: authorization_user_id)

          publish_update(reply_post, payload: { raw: reply.dup }, allow_reply:)

          redis_stream_key = "gpt_cancel:#{reply_post.id}"
          Discourse.redis.setex(redis_stream_key, MAX_STREAM_DELAY_SECONDS, 1)

          cancel_manager ||= DiscourseAi::Completions::CancelManager.new
          context.cancel_manager = cancel_manager
          context
            .cancel_manager
            .start_monitor(delay: 0.2) do
              context.cancel_manager.cancel! if !Discourse.redis.get(redis_stream_key)
            end

          context.cancel_manager.add_callback(
            lambda do
              if !allow_reply || allow_reply.call
                reply_post.update!(raw: reply, cooked: PrettyText.cook(reply))
              end
            end,
          )
        end

        context.skip_show_thinking ||= !bot.agent.class.show_thinking
        post_streamer = PostStreamer.new(delay: Rails.env.test? ? 0 : 0.5) if stream_reply
        started_thinking = false

        if blk && conversation_modality == :streaming
          pending_http_text = +""
          next_http_frame_at = nil
          flush_http_text = ->(force: false) do
            next if pending_http_text.empty?

            now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            next if !force && next_http_frame_at && now < next_http_frame_at

            block_text = pending_http_text
            pending_http_text = +""
            next_http_frame_at = now + HTTP_REPLY_FRAME_INTERVAL
            blk.call(block_text) if !allow_reply || allow_reply.call
          end
        end

        new_custom_prompts =
          bot.reply(context) do |partial, placeholder, type|
            if context.skip_show_thinking && %i[thinking partial_tool partial_invoke].include?(type)
              next
            end
            next if type == :structured_output && !partial.finished?

            if should_start_thinking?(partial:, context:, type:, started_thinking:, placeholder:)
              reply << "\n\n" if reply.present? && !reply.end_with?("\n")
              reply << "<details class='ai-thinking'><summary>#{I18n.t("discourse_ai.ai_bot.thinking")}</summary>\n\n"
              started_thinking = true
            elsif should_stop_thinking?(partial:, context:, type:, started_thinking:, placeholder:)
              reply << "\n" if !reply.end_with?("\n")
              reply << "</details>\n\n"
              started_thinking = false
            end

            if type == :thinking && partial.present? && placeholder.blank? && started_thinking &&
                 !reply.end_with?("\n")
              reply << "\n\n"
            end

            reply << partial
            raw = reply.dup
            raw << "\n\n" << placeholder if placeholder.present?

            if blk && type != :thinking && type != :partial_tool && type != :partial_invoke
              if flush_http_text && type.nil?
                pending_http_text << partial
                flush_http_text.call
              else
                flush_http_text&.call(force: true)
                blk.call(partial) if !allow_reply || allow_reply.call
              end
            end

            if post_streamer
              post_streamer.run_later do
                Discourse.redis.expire(redis_stream_key, MAX_STREAM_DELAY_SECONDS)
                publish_update(reply_post, payload: { raw: raw }, allow_reply:)
              end
            end
          end

        flush_http_text&.call(force: true)

        return if reply.blank? || silent_mode || (allow_reply && !allow_reply.call)

        if started_thinking
          reply << "\n\n</details>"
          started_thinking = false
        end

        if stream_reply
          post_streamer.finish
          post_streamer = nil

          # land the final message prior to saving so we don't clash
          reply_post.cooked = PrettyText.cook(reply)
          publish_final_update(reply_post, allow_reply:)
          return if allow_reply && !allow_reply.call

          reply_post.revise(
            bot.bot_user,
            { raw: reply },
            skip_validations: true,
            skip_revision: true,
          )
        elsif existing_reply_post
          reply_post = existing_reply_post
          reply_post.revise(
            bot.bot_user,
            { raw: reply },
            skip_validations: true,
            force_new_version: true,
            bypass_rate_limiter: true,
          )
          save_ai_custom_fields(reply_post, authorization_user_id: authorization_user_id)
        else
          reply_post =
            PostCreator.create!(
              reply_user,
              topic_id: post.topic_id,
              raw: reply,
              skip_validations: true,
              post_type: post_type,
              skip_guardian: true,
              custom_fields: ai_custom_fields(authorization_user_id: authorization_user_id),
            )
        end

        return if allow_reply && !allow_reply.call

        # a bit messy internally, but this is how we tell
        is_thinking = new_custom_prompts.any? { |prompt| prompt[4].present? }

        if previous_custom_prompts || is_thinking || new_custom_prompts.length > 1
          reply_post.post_custom_prompt ||= reply_post.build_post_custom_prompt(custom_prompt: [])
          prompt = (previous_custom_prompts || []).dup
          prompt.concat(new_custom_prompts)
          reply_post.post_custom_prompt.update!(custom_prompt: prompt)
        elsif !append_to_existing_reply
          reply_post.post_custom_prompt&.destroy!
        end

        reply_completed = true
        reply_post
      rescue DiscourseAi::Completions::ContextPreparation::Error => error
        return if silent_mode || error.reason == "cancelled" || (allow_reply && !allow_reply.call)
        failure_reply =
          "#{reply}#{started_thinking ? "\n\n</details>" : ""}\n\n#{error.message}".strip
        failure_reply = "#{original_reply_raw}\n\n#{error.message}" if existing_reply_post &&
          reply.blank?
        if reply_post
          reply_post.revise(
            bot.bot_user,
            { raw: failure_reply },
            skip_validations: true,
            skip_revision: true,
          )
        else
          reply_post =
            PostCreator.create!(
              bot.bot_user,
              topic_id: post.topic_id,
              raw: failure_reply,
              skip_validations: true,
              skip_guardian: true,
              post_type: post_type,
              custom_fields: ai_custom_fields(authorization_user_id: authorization_user_id),
            )
        end
        persist_failure_evidence(
          reply_post,
          error.raw_context,
          previous_custom_prompts,
          allow_reply:,
        )
        flush_http_text&.call(force: true)
        blk&.call(error.message) if !allow_reply || allow_reply.call
        nil
      rescue LlmCreditAllocation::CreditLimitExceeded => e
        return if silent_mode || (allow_reply && !allow_reply.call)

        reset_time = e.allocation&.formatted_reset_time || ""
        locale_key = post.user.admin? ? "limit_exceeded_admin" : "limit_exceeded_user"
        error_message =
          I18n.t("discourse_ai.llm_credit_allocation.#{locale_key}", reset_time: reset_time)

        if reply_post
          reply = original_reply_raw if existing_reply_post && reply.blank?
          reply = "#{reply}#{started_thinking ? "\n\n</details>" : ""}\n\n#{error_message}"
          reply_post.revise(
            bot.bot_user,
            { raw: reply },
            skip_validations: true,
            skip_revision: true,
          )
        else
          reply_post =
            PostCreator.create!(
              bot.bot_user,
              topic_id: post.topic_id,
              raw: error_message,
              skip_validations: true,
              skip_guardian: true,
              post_type: post_type,
              custom_fields: ai_custom_fields(authorization_user_id: authorization_user_id),
            )
        end

        persist_failure_evidence(
          reply_post,
          context&.partial_raw_context,
          previous_custom_prompts,
          allow_reply:,
        )
        nil
      rescue => e
        raise if allow_reply && !allow_reply.call

        if !reply_post && context&.partial_raw_context.present?
          details = e.message.to_s
          failure_reply =
            "#{reply}#{started_thinking ? "\n\n</details>" : ""}\n\n#{I18n.t("discourse_ai.ai_bot.reply_error", details: details)}"
          reply_post =
            PostCreator.create!(
              bot.bot_user,
              topic_id: post.topic_id,
              raw: failure_reply,
              skip_validations: true,
              skip_guardian: true,
              post_type: post_type,
              custom_fields: ai_custom_fields(authorization_user_id: authorization_user_id),
            )
        end
        if reply_post
          reply = original_reply_raw if existing_reply_post && reply.blank?
          details = e.message.to_s
          reply =
            "#{reply}#{started_thinking ? "\n\n</details>" : ""}\n\n#{I18n.t("discourse_ai.ai_bot.reply_error", details: details)}"
          reply_post.revise(
            bot.bot_user,
            { raw: reply },
            skip_validations: true,
            skip_revision: true,
          )
        end
        persist_failure_evidence(
          reply_post,
          context&.partial_raw_context,
          previous_custom_prompts,
          allow_reply:,
        )
        raise e
      ensure
        context.cancel_manager.stop_monitor if context&.cancel_manager

        post_streamer&.finish(skip_callback: true)
        publish_final_update(reply_post, allow_reply:) if stream_reply

        if reply_post && allow_reply && !allow_reply.call
          discard_empty_reply(empty_reply_post) if empty_reply_post
        elsif reply_post
          # since we are skipping validations and jobs we
          # may need to fix participant count
          if reply_post.topic&.private_message? && reply_post.topic.participant_count < 2
            reply_post.topic.update!(participant_count: 2)
          end
          if reply_completed && post.post_number == 1 && post.topic.private_message? &&
               auto_set_title && !context.cancel_manager&.cancelled?
            title_playground(reply_post, post.user, allow_reply:)
          end
        end
      end

      def discard_empty_reply(post)
        PostCreator.with_topic_lock(post.topic_id) do
          Post.transaction do
            placeholder =
              Post.lock.find_by(
                id: post.id,
                topic_id: post.topic_id,
                user_id: post.user_id,
                raw: "",
              )
            next if !placeholder

            PostDestroyer.new(
              Discourse.system_user,
              placeholder,
              context: "Discarded empty AI reply",
              skip_staff_log: true,
            ).destroy
          end
        end
      end

      def private_reply_guard(context, reply_user_id:, add_reply_user: false)
        return private_chat_reply_guard(context, reply_user_id) if context.channel_id

        audience = ForumReplyAudience.find(context.topic_id, track_readers: true)
        if audience && add_reply_user && audience.user_ids.exclude?(reply_user_id)
          audience =
            audience.with(
              user_ids: audience.user_ids | [reply_user_id],
              fingerprint: nil,
              delivery_user_ids: audience.delivery_user_ids | [reply_user_id],
            )
        end
        required_ids =
          [context.user&.id, reply_user_id].select { |id| audience&.includes_reader?(id) }
        lock = Mutex.new

        lambda do |with_forum_audience: false|
          lock.synchronize do
            next false if !audience

            current =
              ForumReplyAudience.find(context.topic_id, track_readers: true, previous: audience)
            # a reader who leaves cannot rejoin the same reply
            if !current.equal?(audience)
              audience =
                if current && current.subset_of?(audience) &&
                     required_ids.all? { |id| current.includes_reader?(id) }
                  current
                end
            end
            with_forum_audience ? audience : !!audience
          end
        end
      end

      def private_chat_reply_guard(context, reply_user_id)
        tool = DiscourseAi::Agents::Tools::FindCategory
        member_ids = tool.conversation_member_ids(context)&.to_set
        required_ids = member_ids & [context.user&.id, reply_user_id] if member_ids
        lock = Mutex.new

        lambda do
          lock.synchronize do
            next false if !member_ids

            current = ActiveRecord::Base.uncached { tool.conversation_member_ids(context)&.to_set }
            member_ids =
              (current if current && current.subset?(member_ids) && required_ids.subset?(current))
            !!member_ids
          end
        end
      end

      def persist_failure_evidence(
        reply_post,
        entries,
        previous_custom_prompts = nil,
        allow_reply: nil
      )
        return if !reply_post || entries.blank? || (allow_reply && !allow_reply.call)
        preserved = (previous_custom_prompts || []).dup + entries
        if preserved.last && [nil, "model"].include?(preserved.last[2])
          preserved.last[0] = "#{preserved.last[0]}\n\n#{reply_post.raw}"
        else
          preserved << [
            reply_post.raw,
            bot.bot_user.username,
            nil,
            nil,
            nil,
            nil,
            nil,
            entries.first[7],
          ]
        end
        record = reply_post.post_custom_prompt || reply_post.build_post_custom_prompt
        record.update!(custom_prompt: preserved)
      end

      def ai_custom_fields(authorization_user_id: nil)
        fields = {
          DiscourseAi::AiBot::POST_AI_LLM_NAME_FIELD => bot.llm.llm_model.display_name,
          DiscourseAi::AiBot::POST_AI_LLM_MODEL_ID_FIELD => bot.llm.llm_model.id,
          DiscourseAi::AiBot::POST_AI_AGENT_ID_FIELD => bot.agent.id,
        }
        if authorization_user_id
          fields[
            DiscourseAi::AiBot::POST_AI_AGENT_AUTHORIZATION_USER_ID_FIELD
          ] = authorization_user_id
        end
        fields
      end

      def save_ai_custom_fields(reply_post, authorization_user_id: nil)
        reply_post.custom_fields.merge!(ai_custom_fields(authorization_user_id:))
        reply_post.save_custom_fields
      end

      def should_stop_thinking?(partial:, context:, type:, started_thinking:, placeholder:)
        return false if context.skip_show_thinking
        return false if !started_thinking
        return false if partial.blank? && placeholder.blank?
        return true if type.nil? || type == :structured_output || type == :custom_raw

        false
      end

      def should_start_thinking?(partial:, context:, type:, started_thinking:, placeholder:)
        return false if context.skip_show_thinking
        return false if started_thinking
        return false if partial.blank? && placeholder.blank?
        return false if type.nil? || type == :structured_output || type == :custom_raw

        true
      end

      def available_bot_users
        @available_bots ||= User.where(id: EntryPoint.historical_bot_user_ids)
      end

      def publish_final_update(reply_post, allow_reply: nil)
        return if @published_final_update || !reply_post
        audience = authorized_forum_audience(reply_post, allow_reply)
        return if !audience

        publish_forum_update(reply_post, { cooked: reply_post.cooked, done: true }, audience)
        # clients subscribe at position -2 to receive the final message
        publish_forum_update(reply_post, { noop: true }, audience)
        @published_final_update = true
      end

      def can_attach?(post)
        return false if bot.bot_user.nil?
        return false if post.topic.private_message? && post.post_type != Post.types[:regular]
        return false if !post.user.in_any_groups?(SiteSetting.ai_bot_allowed_groups_map)
        return false if post.custom_fields[BYPASS_AI_REPLY_CUSTOM_FIELD].present?

        true
      end

      def schedule_bot_reply(post, authorization_user: post.user)
        agent_id = DiscourseAi::Agents::Agent.system_agents[bot.agent.class] || bot.agent.class.id
        ::Jobs.enqueue(
          :create_ai_reply,
          post_id: post.id,
          bot_user_id: bot.bot_user.id,
          agent_id: agent_id,
          llm_model_id: bot.model.id,
          model_selection_source: @model_selection_source.to_s,
          authorization_user_id: authorization_user&.id,
        )
      end

      def context(topic)
        {
          site_url: Discourse.base_url,
          site_title: SiteSetting.title,
          site_description: SiteSetting.site_description,
          time: Time.zone.now,
          participants: topic.allowed_users.map(&:username).join(", "),
        }
      end

      def authorized_forum_audience(reply_post, allow_reply)
        audience =
          if allow_reply
            allow_reply.call(with_forum_audience: true)
          else
            ForumReplyAudience.find(reply_post.topic_id, track_readers: true)
          end
        audience if audience && audience.delivery_user_ids.present?
      end

      def publish_update(reply_post, payload:, allow_reply: nil)
        audience = authorized_forum_audience(reply_post, allow_reply)
        publish_forum_update(reply_post, payload, audience) if audience
      end

      def publish_forum_update(reply_post, payload, audience)
        payload = { post_id: reply_post.id, post_number: reply_post.post_number }.merge(payload)

        MessageBus.publish(
          "discourse-ai/ai-bot/topic/#{reply_post.topic_id}",
          payload,
          user_ids: audience.delivery_user_ids,
          max_backlog_size: 2,
          max_backlog_age: MAX_STREAM_DELAY_SECONDS,
        )
      end
    end
  end
end
